.pragma library

function formatTime(seconds) {
    if (!isFinite(seconds) || seconds < 0)
        seconds = 0
    seconds = Math.floor(seconds)
    var h = Math.floor(seconds / 3600)
    var m = Math.floor((seconds % 3600) / 60)
    var s = seconds % 60
    var mm = (h > 0 && m < 10 ? "0" : "") + m
    var ss = (s < 10 ? "0" : "") + s
    return (h > 0 ? h + ":" : "") + mm + ":" + ss
}

function formatSize(bytes) {
    if (bytes === undefined || bytes < 0)
        return ""
    var units = ["B", "KB", "MB", "GB", "TB"]
    var i = 0
    var v = bytes
    while (v >= 1024 && i < units.length - 1) {
        v /= 1024
        i++
    }
    return (i === 0 ? v : v.toFixed(v < 10 ? 1 : 0)) + " " + units[i]
}

// ISO 639-2 codes (as found in Matroska files) -> ISO 639-1
var iso639_2 = {
    "ger": "de", "deu": "de", "eng": "en", "fre": "fr", "fra": "fr", "spa": "es",
    "ita": "it", "dut": "nl", "nld": "nl", "pol": "pl", "por": "pt", "rus": "ru",
    "fin": "fi", "swe": "sv", "dan": "da", "nor": "nb", "nob": "nb", "cze": "cs",
    "ces": "cs", "hun": "hu", "tur": "tr", "jpn": "ja", "chi": "zh", "zho": "zh",
    "kor": "ko", "gre": "el", "ell": "el", "ara": "ar", "heb": "he", "hin": "hi",
    "ukr": "uk", "rum": "ro", "ron": "ro", "bul": "bg", "hrv": "hr", "srp": "sr",
    "slv": "sl", "slo": "sk", "slk": "sk", "est": "et", "lav": "lv", "lit": "lt",
    "ice": "is", "isl": "is", "tha": "th", "vie": "vi", "ind": "id", "may": "ms",
    "msa": "ms", "cat": "ca", "baq": "eu", "eus": "eu", "glg": "gl", "per": "fa",
    "fas": "fa"
}

function languageName(code) {
    if (!code)
        return ""
    var c = code.toLowerCase()
    if (iso639_2[c])
        c = iso639_2[c]
    if (c.length !== 2)
        return code
    var name = Qt.locale(c).nativeLanguageName
    if (!name || Qt.locale(c).name === "C")
        return code
    return name.charAt(0).toUpperCase() + name.slice(1)
}

function channelText(n) {
    switch (n) {
    case 0: return ""
    case 1: return "Mono"
    case 2: return "Stereo"
    case 6: return "5.1"
    case 8: return "7.1"
    default: return n + " ch"
    }
}

function fileName(url) {
    var s = String(url)
    if (s.charAt(s.length - 1) === "/")
        s = s.slice(0, -1)
    var name = s.substring(s.lastIndexOf("/") + 1)
    try {
        return decodeURIComponent(name)
    } catch (e) {
        return name
    }
}

// Path of a local file, "" for anything else
function localPath(url) {
    var s = String(url)
    if (s.indexOf("file://") === 0) {
        try {
            return decodeURIComponent(s.substring(7))
        } catch (e) {
            return s.substring(7)
        }
    }
    return s.charAt(0) === "/" ? s : ""
}

// Host part of a URL without credentials, "" for local files
function hostOf(url) {
    var s = String(url)
    var i = s.indexOf("://")
    if (i < 0)
        return ""
    var rest = s.substring(i + 3)
    var slash = rest.indexOf("/")
    var authority = slash < 0 ? rest : rest.substring(0, slash)
    var at = authority.lastIndexOf("@")
    return s.substring(0, i) + "://" + authority.substring(at + 1)
}

// URL without the password, for display
function hidePassword(url) {
    var s = String(url)
    var i = s.indexOf("://")
    if (i < 0)
        return s
    var rest = s.substring(i + 3)
    var slash = rest.indexOf("/")
    var authority = slash < 0 ? rest : rest.substring(0, slash)
    var path = slash < 0 ? "" : rest.substring(slash)
    var at = authority.lastIndexOf("@")
    if (at < 0)
        return s
    var cred = authority.substring(0, at)
    var colon = cred.indexOf(":")
    if (colon >= 0)
        cred = cred.substring(0, colon)
    try {
        cred = decodeURIComponent(cred)
    } catch (e) { }
    return s.substring(0, i + 3) + cred + authority.substring(at) + path
}

// scheme://user:password@host:port/path. FFmpeg percent-decodes the
// credentials but takes the path verbatim, so only credentials are encoded.
function buildUrl(server) {
    var url = server.scheme + "://"
    if (server.user) {
        url += encodeURIComponent(server.user)
        if (server.password)
            url += ":" + encodeURIComponent(server.password)
        url += "@"
    }
    var host = String(server.host).trim()
    // bare IPv6 addresses (two or more colons) need brackets
    url += host.split(":").length > 2 && host.charAt(0) !== "[" ? "[" + host + "]" : host
    if (server.port > 0)
        url += ":" + server.port
    var path = String(server.path || "/").trim()
    if (path.charAt(0) !== "/")
        path = "/" + path
    return url + path
}

// Splits the password off a URL.
// base: the URL without password (user kept), key: "scheme://user@host:port"
// under which the password is kept in Sailfish Secrets, password: decoded.
function splitCredentials(url) {
    var s = String(url)
    var none = { base: s, key: "", password: "" }
    var i = s.indexOf("://")
    if (i < 0)
        return none
    var scheme = s.substring(0, i).toLowerCase()
    var rest = s.substring(i + 3)
    var slash = rest.indexOf("/")
    var authority = slash < 0 ? rest : rest.substring(0, slash)
    var path = slash < 0 ? "" : rest.substring(slash)
    var at = authority.lastIndexOf("@")
    if (at < 0)
        return none
    var cred = authority.substring(0, at)
    var hostPort = authority.substring(at + 1)
    var colon = cred.indexOf(":")
    var user = colon < 0 ? cred : cred.substring(0, colon)
    var password = colon < 0 ? "" : cred.substring(colon + 1)
    try {
        password = decodeURIComponent(password)
    } catch (e) { }
    return {
        base: scheme + "://" + user + "@" + hostPort + path,
        key: scheme + "://" + user + "@" + hostPort.toLowerCase(),
        password: password
    }
}

// base URL (with user, without password) plus password
function withPassword(url, password) {
    var c = splitCredentials(url)
    if (!c.key || !password)
        return url
    var i = c.base.indexOf("://") + 3
    var at = c.base.indexOf("@", i)
    return c.base.substring(0, at) + ":" + encodeURIComponent(password) + c.base.substring(at)
}

// Takes apart what was typed into the server field, which may be a whole
// address like "ftp://user@host:2121/path" or "host:2121".
// Returns the parts that were found; host is always set.
function parseHostInput(text) {
    var s = String(text).trim()
    var r = { host: s }
    var i = s.indexOf("://")
    if (i > 0) {
        r.scheme = s.substring(0, i).toLowerCase()
        s = s.substring(i + 3)
    }
    var slash = s.indexOf("/")
    if (slash >= 0) {
        if (slash < s.length - 1)
            r.path = s.substring(slash)
        s = s.substring(0, slash)
    }
    var at = s.lastIndexOf("@")
    if (at >= 0) {
        var cred = s.substring(0, at)
        var colon = cred.indexOf(":")
        try {
            r.user = decodeURIComponent(colon < 0 ? cred : cred.substring(0, colon))
        } catch (e) {
            r.user = colon < 0 ? cred : cred.substring(0, colon)
        }
        s = s.substring(at + 1)
    }
    var m = s.match(/^\[([^\]]+)\](?::(\d+))?$/) // [IPv6]:port
    if (m) {
        s = m[1]
        if (m[2])
            r.port = parseInt(m[2])
    } else if (s.split(":").length === 2) {     // host:port
        var p = s.substring(s.indexOf(":") + 1)
        s = s.substring(0, s.indexOf(":"))
        if (/^\d+$/.test(p))
            r.port = parseInt(p)
    }
    r.host = s
    return r
}

// credential key of a saved server (see splitCredentials)
function serverKey(server) {
    if (!server.user)
        return ""
    return splitCredentials(buildUrl({ scheme: server.scheme, host: server.host, port: server.port,
                                       user: server.user, password: "", path: "/" })).key
}
