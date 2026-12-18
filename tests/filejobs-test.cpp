// FileJobs on real files: filejobs-test <work folder> <folder on another storage>
// Both folders are created and removed by the test and must not exist before.
#include "../src/filejobs.h"
#include "../src/fileops.h"

#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFileInfo>
#include <QTimer>
#include <clocale>
#include <cstdio>
#include <sys/stat.h>

static int failures = 0;
static int checks = 0;
static void check(bool ok, const QString &what, const QString &info = QString())
{
    ++checks;
    printf("%s %s%s\n", ok ? "OK  " : "FAIL", qPrintable(what), info.isEmpty() ? "" : qPrintable(" (" + info + ")"));
    if (!ok)
        ++failures;
}
static void write(const QString &p, const QByteArray &d)
{
    QDir().mkpath(QFileInfo(p).absolutePath());
    QFile f(p);
    f.open(QIODevice::WriteOnly);
    f.write(d);
}
static QByteArray read(const QString &p)
{
    QFile f(p);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray("<missing>");
}
static QStringList ls(const QString &p)
{
    return QDir(p).entryList(QDir::AllEntries | QDir::Hidden | QDir::System | QDir::NoDotAndDotDot, QDir::Name);
}

struct Done { QString op, path, target, error; bool ok; };

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    setvbuf(stdout, nullptr, _IONBF, 0);
    if (argc != 3 || QFileInfo::exists(argv[1]) || QFileInfo::exists(argv[2])) {
        printf("usage: filejobs-test <new work folder> <new folder on another storage>\n");
        return 2;
    }
    const QString w = QString::fromLocal8Bit(argv[1]), card = QString::fromLocal8Bit(argv[2]);
    QDir().mkpath(w + "/ziel");
    QDir().mkpath(card);
    struct stat a, b;
    check(::stat(qPrintable(w), &a) == 0 && ::stat(qPrintable(card), &b) == 0 && a.st_dev != b.st_dev, "two storages");
    QByteArray big(8 * 1024 * 1024, 'x');
    for (int i = 0; i < big.size(); i += 777)
        big[i] = char(i % 251);

    FileJobs jobs;
    QList<Done> done;
    QObject::connect(&jobs, &FileJobs::finished, [&](const QString &op, const QString &p, const QString &t, bool ok, const QString &e) {
        done << Done{ op, p, t, e, ok };
    });
    // waits until the queue is empty; the time limit only catches a hanging job
    auto wait = [&]() {
        while (jobs.busy()) {
            QEventLoop loop;
            QObject::connect(&jobs, &FileJobs::finished, &loop, &QEventLoop::quit);
            QTimer::singleShot(60000, &loop, [&]() { printf("FAIL job hangs\n"); exit(3); });
            loop.exec();
        }
        return done.last();
    };
    auto fill = [&]() {
        write(w + "/Film ä.mkv", big);
        write(w + "/Film ä.srt", "srt");
        write(w + "/Film ä.de.srt", "de");
        write(w + "/Film ä.2.mkv", "zwei");
        write(w + "/Film ä.2.srt", "srt2");
        write(w + "/Film ähnlich.srt", "anders");
        write(w + "/Film ä.txt", "text");
    };
    fill();
    const QString film = w + "/Film ä.mkv";
    const QStringList subs = jobs.subtitlesOf(film);
    check(subs.size() == 2 && subs.contains(w + "/Film ä.srt") && subs.contains(w + "/Film ä.de.srt"), "subtitles of the video only", subs.join(" | "));
    check(jobs.subtitlesOf(w + "/Film ä.2.mkv") == QStringList(w + "/Film ä.2.srt"), "subtitles of the second video");

    jobs.transfer(film, w + "/ziel", false, subs);
    check(jobs.busy() && jobs.op() == "copy" && jobs.name() == "Film ä.mkv", "job runs");
    Done r = wait();
    check(r.ok && r.error.isEmpty() && r.target == w + "/ziel/Film ä.mkv" && read(r.target) == big
          && ls(w + "/ziel") == QStringList({ "Film ä.de.srt", "Film ä.mkv", "Film ä.srt" }), "copy with subtitles", r.error + ls(w + "/ziel").join(" | "));
    jobs.transfer(film, w + "/ziel", false, subs);
    r = wait();
    check(r.ok && r.target == w + "/ziel/Film ä (2).mkv" && read(w + "/ziel/Film ä (2).srt") == "srt" && read(w + "/ziel/Film ä (2).de.srt") == "de",
          "taken name: subtitles get the same new name", ls(w + "/ziel").join(" | "));

    // cancel before it starts copying: the original stays
    jobs.transfer(film, card, true, subs);
    jobs.cancel();
    r = wait();
    check(!r.ok && read(film) == big && ls(card).isEmpty() && read(w + "/Film ä.srt") == "srt", "cancelled move keeps everything", r.error);
    jobs.transfer(film, card, true, subs);
    r = wait();
    check(r.ok && r.error.isEmpty() && read(card + "/Film ä.mkv") == big && read(card + "/Film ä.srt") == "srt" && !QFile::exists(film)
          && !QFile::exists(w + "/Film ä.srt") && read(w + "/Film ä.2.srt") == "srt2" && read(w + "/Film ä.txt") == "text", "move to the card with subtitles", r.error);
    jobs.transfer(card + "/Film ä.mkv", w, true, jobs.subtitlesOf(card + "/Film ä.mkv"));
    r = wait();
    check(r.ok && read(film) == big && read(w + "/Film ä.de.srt") == "de" && ls(card).isEmpty(), "and back", r.error);

    const QString tmp = QString("/tmp/filejobs-test-%1").arg(app.applicationPid());
    QDir().mkpath(tmp);
    jobs.transfer(film, tmp, true, subs);
    r = wait();
    check(!r.ok && read(film) == big && ls(tmp).isEmpty(), "temporary storage refused", r.error);
    QDir(tmp).removeRecursively();

    // a queue: everything runs, in order
    done.clear();
    jobs.transfer(w + "/Film ä.txt", w + "/ziel", false);
    jobs.remove(w + "/Film ä.2.mkv");
    jobs.remove(w + "/gibt es nicht");
    jobs.remove(w + "/Film ä.2.srt");
    wait();
    check(done.size() == 4 && done[0].ok && done[1].ok && !done[2].ok && done[3].ok && done[1].op == "delete"
          && !QFile::exists(w + "/Film ä.2.mkv") && !QFile::exists(w + "/Film ä.2.srt") && read(w + "/ziel/Film ä.txt") == "text",
          "queue runs in order, an error does not stop it", done.size() > 2 ? done[2].error : QString());
    check(!FileOps::blocked(QDir::homePath()).isEmpty() && !FileOps::blocked("/home").isEmpty(), "home folder protected");

    // closing the app during a move: either complete or untouched, never half
    {
        FileJobs closing;
        closing.transfer(film, card, true);
    }
    const bool here = read(film) == big, there = read(card + "/Film ä.mkv") == big;
    check(here != there && ls(card).filter(".archivar-").isEmpty(), "closing during a move leaves exactly one complete file",
          here ? "still the original" : "already moved");

    check(ls(w).filter(".archivar-").isEmpty() && ls(w + "/ziel").filter(".archivar-").isEmpty(), "no temporary files left");
    QDir(w).removeRecursively();
    QDir(card).removeRecursively();
    printf("%d checks, %d failure(s)\n", checks, failures);
    return failures ? 1 : 0;
}
