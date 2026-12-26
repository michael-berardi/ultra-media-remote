// UltraMediaRemote CLI. An optional `<program>.swift-bridge` helper beside the
// program is used when present; its source is not part of this repository.
// Neither an adapter nor the helper is required to build, test or run.
#[axiom]
extern "C" {
    fn usleep(microseconds: u32) -> i32;

}

fn help() {
    println!("ultra-media-remote — read macOS Now Playing state and control playback");
    println!("\nUsage:\n  ultra-media-remote [--json] <command> [arguments]\n");
    println!("Commands:");
    println!("  now, now-playing       Print the current Now Playing item as JSON (null when idle)");
    println!("  snapshot, status       Print Now Playing, transport capabilities and volume as JSON");
    println!("  caps                   Print transport capabilities as JSON");
    println!("  play, pause            Start or pause playback");
    println!("  play-pause, toggle     Toggle playback");
    println!("  next                   Skip to the next item");
    println!("  previous               Return to the previous item");
    println!("  seek <seconds>         Seek to an absolute position in seconds");
    println!("  volume [0..1]          Read or set the default output volume");
    println!("  watch                  Print one JSON line whenever the Now Playing item changes");
    println!("\nGlobal options:");
    println!("  --json                 JSON output (default for media commands)");
    println!("  --version, -V          Print the CLI version");
    println!("  --help, -h, help       Print this help");
    println!("\nExit status: 0 on success, 1 when a media operation was not delivered, 2 on");
    println!("invalid arguments. The adapter is discovered next to this binary (mediaremote/");
    println!("or lib/mediaremote/) or via ULTRA_MEDIA_REMOTE_ADAPTER_DIR.");
}

fn usage(message: &str) -> i32 {
    eprintln!("ultra-media-remote: {}", message);
    eprintln!("Run 'ultra-media-remote --help' for usage.");
    2
}

// Escape only ASCII controls, copying UTF-8 spans intact. Most metadata
// passes through std::json::stringify; this is for newly constructed strings.
fn quote(text: &str) -> String {
    let hex = "0123456789abcdef";
    let mut out = "\"".to_string();
    let mut start: usize = 0;
    for i in 0..text.len() {
        let c = text[i] as usize;
        if c < 32 || c == 34 || c == 92 {
            out.push_str(text.slice(start, i));
            if c == 34 { out.push_str("\\\""); }
            else if c == 92 { out.push_str("\\\\"); }
            else if c == 10 { out.push_str("\\n"); }
            else if c == 13 { out.push_str("\\r"); }
            else if c == 9 { out.push_str("\\t"); }
            else {
                out.push_str("\\u00");
                out.push_str(hex.slice(c / 16, c / 16 + 1));
                out.push_str(hex.slice(c % 16, c % 16 + 1));
            }
            start = i + 1;
        }
    }
    out.push_str(text.slice(start, text.len()));
    out.push_str("\"");
    out
}

// Clack reads "nan", "inf" and out-of-range numbers and prints numbers without an exponent, as Rust does.
// A position or a volume is a finite number, and JSON gets the short form.
fn finite_f64(text: &str) -> Result<f64,String> {
    let parsed = text.parse_f64();
    if parsed.is_ok() {
        let n = parsed.unwrap();
        if n - n == 0.0 { return Ok(n); }
    }
    Err("not a finite number".to_string())
}

fn decimal(n: f64) -> String {
    if n == 0.0 { return "0".to_string(); }
    if n >= 1e21 || n <= -1e21 { return format!("{:e}", n).replace("e", "e+"); }
    if n < 0.000001 && n > -0.000001 { return format!("{:e}", n); }
    format!("{}", n)
}

/// Without the spaces around it. Spaces beyond ASCII are part of a title.
fn trimmed(text: &str) -> String { text.trim_ascii().to_string() }

fn valid_id(s: &str) -> bool {
    if s.len() != 11 { return false; }
    for i in 0..s.len() {
        let c = s[i] as i64;
        if !(c >= 65 && c <= 90 || c >= 97 && c <= 122 || c >= 48 && c <= 57 || c == 45 || c == 95) { return false; }
    }
    true
}

fn video_id(raw: &str) -> String {
    if valid_id(raw) { return raw.to_string(); }
    let parts = trimmed(raw).split("://");
    if parts.len() != 2 { return String::new(); }
    let scheme = parts[0].to_lowercase();
    if scheme != "http" && scheme != "https" { return String::new(); }
    let path = parts[1].split("#")[0].split("?");
    let segments = path[0].split("/");
    if segments.len() < 2 { return String::new(); }
    let authority = segments[0].split("@");
    let host = authority[authority.len() - 1].split(":")[0].to_lowercase();
    let mut candidate = String::new();
    if host == "youtu.be" && segments.len() == 2 {
        candidate = segments[1].clone();
    } else if host == "youtube.com" || host == "www.youtube.com" || host == "m.youtube.com" {
        if segments.len() == 2 && segments[1].to_lowercase() == "watch" && path.len() > 1 {
            for param in path[1].split("&") {
                if param.starts_with("v=") {
                    candidate = param.slice(2, param.len());
                    break;
                }
            }
        } else if segments.len() > 2 && (segments[1] == "embed" || segments[1] == "live" || segments[1] == "shorts") {
            candidate = segments[2].clone();
        }
    }
    if valid_id(candidate.as_str()) { return candidate; }
    String::new()
}

fn youtube(a: &str, b: &str) -> String {
    let first = video_id(a);
    let second = video_id(b);
    if first != "" && (second == "" || first == second) { return quote(first.as_str()); }
    if first == "" && second != "" { return quote(second.as_str()); }
    "null".to_string()
}

fn raw_string(obj: &Json, key: &str) -> String {
    let opt = obj.get(key);
    if opt.is_some() {
        let value = opt.unwrap();
        if value.is_str() { return value.as_str().to_string(); }
    }
    String::new()
}

fn string_field(obj: &Json, key: &str, adapter: bool, trim: bool) -> String {
    let opt = obj.get(key);
    if opt.is_some() {
        let value = opt.unwrap();
        if value.is_str() {
            if adapter {
                let s = trimmed(value.as_str());
                if s == "" { return "null".to_string(); }
                if trim { return quote(s.as_str()); }
            }
            return std::json::stringify(&value);
        }
    }
    "null".to_string()
}

fn boolean(obj: &Json, key: &str, fallback: &str) -> String {
    let opt = obj.get(key);
    if opt.is_some() {
        let value = opt.unwrap();
        if value.is_bool() { return std::json::stringify(&value); }
    }
    fallback.to_string()
}

fn integer(obj: &Json, key: &str, pid: bool) -> String {
    let opt = obj.get(key);
    if opt.is_some() {
        let value = opt.unwrap();
        if value.is_int() {
            let n = value.as_i64();
            if !pid || (n > 0 && n <= 2147483647) { return std::json::stringify(&value); }
        }
    }
    "null".to_string()
}

fn number(obj: &Json, key: &str, fallback: f64) -> f64 {
    let opt = obj.get(key);
    if opt.is_some() {
        let value = opt.unwrap();
        if value.is_int() || value.is_float() { return value.as_f64(); }
    }
    fallback
}

fn artwork(obj: &Json) -> String {
    let mime = trimmed(raw_string(obj, "artworkMimeType").as_str());
    if !mime.starts_with("image/") { return "null".to_string(); }
    let data = trimmed(raw_string(obj, "artworkData").as_str());
    if data.len() == 0 || data.len() > 1048576 { return "null".to_string(); }
    let url = format!("data:{};base64,{}", mime, data);
    quote(url.as_str())
}

fn now_json(payload: &str, adapter: bool) -> String {
    if payload.len() > 1572864 { return "null".to_string(); }
    let parsed = std::json::parse(payload);
    if parsed.is_err() { return "null".to_string(); }
    let obj: Json = parsed.unwrap();
    if !obj.is_object() { return "null".to_string(); }
    let title = string_field(&obj, "title", adapter, true);
    let artist = string_field(&obj, "artist", adapter, true);
    let album = string_field(&obj, "album", adapter, true);
    let uid_key = if adapter { "uniqueIdentifier" } else { "unique_identifier" };
    let cid_key = if adapter { "contentItemIdentifier" } else { "content_item_identifier" };
    let uid = string_field(&obj, uid_key, adapter, false);
    let cid = string_field(&obj, cid_key, adapter, false);
    let media = integer(&obj, if adapter { "mediaType" } else { "media_type" }, false);
    if adapter && title == "null" && artist == "null" && album == "null" && uid == "null" && cid == "null" && media == "null" {
        return "null".to_string();
    }
    let app = string_field(&obj, if adapter { "applicationName" } else { "app_name" }, adapter, true);
    let bundle = string_field(&obj, if adapter { "bundleIdentifier" } else { "bundle_id" }, adapter, true);
    let video = youtube(raw_string(&obj, uid_key).as_str(), raw_string(&obj, cid_key).as_str());
    let music = boolean(&obj, if adapter { "isMusicApp" } else { "is_music_app" }, "null");
    let pid = integer(&obj, if adapter { "processIdentifier" } else { "pid" }, true);
    let mut elapsed = number(&obj, if adapter { "elapsedTimeNow" } else { "elapsed_seconds" }, -1.0);
    if adapter && elapsed < 0.0 { elapsed = number(&obj, "elapsedTime", -1.0); }
    let duration = number(&obj, if adapter { "duration" } else { "duration_seconds" }, -1.0);
    let mut playing = boolean(&obj, if adapter { "playing" } else { "is_playing" }, "null");
    if adapter && playing == "null" {
        let rate = obj.get("playbackRate");
        if rate.is_some() {
            let value = rate.unwrap();
            if value.is_int() || value.is_float() { playing = format!("{}", value.as_f64() > 0.0); }
        }
    }
    let art = if adapter { artwork(&obj) } else { "null".to_string() };
    let liked = boolean(&obj, if adapter { "isLiked" } else { "is_liked" }, "null");
    let disliked = boolean(&obj, if adapter { "isBanned" } else { "is_disliked" }, "null");
    let like = boolean(&obj, if adapter { "supportsIsLiked" } else { "supports_like" }, "false");
    let dislike = boolean(&obj, if adapter { "supportsIsBanned" } else { "supports_dislike" }, "false");
    let mut out = format!("{{\"title\":{},\"artist\":{},\"album\":{},\"app_name\":{},\"bundle_id\":{}", title, artist, album, app, bundle);
    out.push_str(format!(",\"unique_identifier\":{},\"content_item_identifier\":{},\"media_type\":{},\"youtube_video_id\":{},\"is_music_app\":{},\"pid\":{}", uid, cid, media, video, music, pid));
    if elapsed >= 0.0 { out.push_str(format!(",\"elapsed_seconds\":{}", decimal(elapsed))); }
    if duration >= 0.0 { out.push_str(format!(",\"duration_seconds\":{}", decimal(duration))); }
    out.push_str(format!(",\"is_playing\":{},\"artwork_data_url\":{},\"is_liked\":{},\"is_disliked\":{},\"supports_like\":{},\"supports_dislike\":{}}}", playing, art, liked, disliked, like, dislike));
    out
}

// Resolve installed symlinks before looking for the staged components.
fn executable(argv0: &str) -> String {
    if argv0.contains("/") { return std::fs::canonicalize(argv0).unwrap_or(String::new()); }
    let path = std::env::var("PATH").unwrap_or(String::new());
    for dir in path.split(":") {
        let file = std::path::join(dir, argv0);
        if std::fs::is_file(&file) { return std::fs::canonicalize(&file).unwrap_or(String::new()); }
    }
    String::new()
}

fn staged(path: &str) -> bool {
    path != "" && std::fs::is_file(std::path::join(path, "mediaremote-adapter.pl")) && std::fs::is_dir(std::path::join(path, "MediaRemoteAdapter.framework"))
}

fn adapter_dir(exe: &str) -> String {
    let specified = std::env::var("ULTRA_MEDIA_REMOTE_ADAPTER_DIR").unwrap_or(String::new());
    if staged(specified.as_str()) { return specified; }
    if exe == "" { return String::new(); }
    let bin = std::path::parent(exe);
    let root = std::path::parent(&bin);
    let mut candidates: Vec<String> = Vec::new();
    candidates.push(std::path::join(&bin, "mediaremote"));
    candidates.push(std::path::join(&bin, "lib/mediaremote"));
    candidates.push(std::path::join(&root, "Resources/mediaremote"));
    candidates.push(std::path::join(&root, "lib/mediaremote"));
    for dir in candidates { if staged(dir.as_str()) { return dir; } }
    String::new()
}

// Only run the optional companion of this executable. Arguments are passed
// as an argv vector, never interpolated into a shell command.
fn native(bridge: &str, action: &str, value: &str) -> String {
    if bridge == "" || !std::fs::is_file(bridge) { return String::new(); }
    let mut args: Vec<String> = Vec::new();
    args.push(action.to_string());
    args.push(value.to_string());
    let result = std::process::run(bridge, args);
    if result.status == 0 { return trimmed(result.stdout.as_str()); }
    String::new()
}

fn adapter(dir: &str, action: &str, value: &str) -> String {
    if dir == "" || !std::fs::is_file("/usr/bin/perl") { return String::new(); }
    let mut args: Vec<String> = Vec::new();
    args.push(std::path::join(dir, "mediaremote-adapter.pl"));
    args.push(std::path::join(dir, "MediaRemoteAdapter.framework"));
    args.push(action.to_string());
    args.push(value.to_string());
    let result = std::process::run("/usr/bin/perl", args);
    if result.status != 0 { return String::new(); }
    if action == "get" { return result.stdout; }
    "sent".to_string()
}

fn now(dir: &str, bridge: &str) -> String {
    let raw = adapter(dir, "get", "--now");
    if raw != "" {
        let line = now_json(raw.as_str(), true);
        if line != "null" { return line; }
    }
    let direct = native(bridge, "get", "");
    now_json(direct.as_str(), false)
}

// Native capability discovery supplies a comma-delimited list of codes
// (empty for unavailable, ',' for send-only). Delimit both sides of matches.
fn capabilities(staged_adapter: bool, codes: &str) -> String {
    let play = staged_adapter || codes != "";
    let previous = staged_adapter || codes.contains(",5,");
    let next = staged_adapter || codes.contains(",4,");
    let like = staged_adapter || codes.contains(",106,");
    let dislike = staged_adapter || codes.contains(",107,");
    format!("{{\"play_pause\":{},\"previous\":{},\"next\":{},\"like\":{},\"dislike\":{}}}", play, previous, next, like, dislike)
}

fn caps(dir: &str, bridge: &str) -> String {
    if dir != "" { return capabilities(true, ""); }
    let codes = native(bridge, "caps", "");
    capabilities(false, codes.as_str())
}

fn volume(bridge: &str) -> String {
    let raw = native(bridge, "volume", "");
    let parsed = finite_f64(raw.as_str());
    if parsed.is_err() { return "null".to_string(); }
    let n = parsed.unwrap();
    if n <= 0.0 { return "0.0".to_string(); }
    if n >= 1.0 { return "1.0".to_string(); }
    decimal(n)
}

fn snapshot(item: &str, commands: &str, scalar: &str) -> String {
    format!("{{\"now_playing\":{},\"capabilities\":{},\"output_volume\":{}}}", item, commands, scalar)
}

fn code(name: &str) -> i32 {
    if name == "play" { return 0; }
    if name == "pause" { return 1; }
    if name == "play-pause" || name == "toggle" { return 2; }
    if name == "next" { return 4; }
    if name == "previous" { return 5; }
    -1
}

fn micros(seconds: f64) -> i64 {
    let n = seconds * 1000000.0;
    if n < 0.0 || n > 9223372036854775808.0 { return -1; }
    if n == 9223372036854775808.0 { return 9223372036854775807; }
    std::math::round(n) as i64
}

fn delivery(name: &str, sent: bool) -> i32 {
    println!("{{\"command\":\"{}\",\"sent\":{}}}", name, sent);
    if sent { 0 } else { 1 }
}

fn invalid_number(command: &str, text: &str) -> String {
    let lower = text.to_lowercase();
    let mut s = lower.clone();
    if s.starts_with("+") || s.starts_with("-") { s = s.slice(1, s.len()); }
    let mut finite = s == "nan" || s == "inf" || s == "infinity";
    // Clack rejects out-of-range exponents during parsing, as well as NaN.
    let parts = s.split("e");
    if parts.len() == 2 && finite_f64(parts[0].as_str()).is_ok() && parts[1].parse_i64().is_ok() {
        finite = true;
    }
    if finite { return format!("'{}' needs a finite number, got '{}'", command, text); }
    format!("'{}' needs a number, got '{}'", command, text)
}

fn dispatch(argv: &Vec<String>) -> i32 {
    let mut args: Vec<String> = Vec::new();
    for i in 1..argv.len() {
        if argv[i] != "--json" { args.push(argv[i].clone()); }
    }
    if args.len() == 0 { return usage("missing command"); }
    let command = args[0].clone();
    if args.len() == 1 && (command == "--version" || command == "-V") {
        println!("ultra-media-remote 0.4.10");
        return 0;
    }
    if args.len() == 1 && (command == "help" || command == "--help" || command == "-h") {
        help();
        return 0;
    }
    let transport = code(command.as_str());
    let item = command == "now" || command == "now-playing";
    let combined = command == "snapshot" || command == "status";
    if command == "seek" {
        if args.len() != 2 { return usage("'seek' takes exactly one number"); }
    } else if command == "volume" {
        if args.len() > 2 { return usage("'volume' takes no more than one number in [0, 1]"); }
    } else if item || combined || command == "caps" || command == "watch" || transport >= 0 {
        if args.len() != 1 { return usage(format!("'{}' takes no arguments", command).as_str()); }
    } else { return usage(format!("unknown command '{}'", command).as_str()); }

    let exe = executable(argv[0].as_str());
    let bridge = if exe == "" { String::new() } else { format!("{}.swift-bridge", exe) };
    let dir = adapter_dir(exe.as_str());
    if args.len() == 2 {
        let parsed = finite_f64(args[1].as_str());
        if parsed.is_err() { return usage(invalid_number(command.as_str(), args[1].as_str()).as_str()); }
        let n = parsed.unwrap();
        let value = decimal(n);
        if command == "volume" {
            if n < 0.0 || n > 1.0 { return usage(format!("'volume' must be between 0 and 1, got {}", args[1]).as_str()); }
            let sent = native(bridge.as_str(), "set-volume", value.as_str()) == "sent";
            println!("{{\"sent\":{},\"volume\":{}}}", sent, value);
            if sent { return 0; }
            return 1;
        }
        let position = micros(n);
        if position < 0 { return delivery("seek", false); }
        let us = format!("{}", position);
        if adapter(dir.as_str(), "seek", us.as_str()) == "sent" { return delivery("seek", true); }
        let sent = native(bridge.as_str(), "seek", value.as_str()) == "sent";
        return delivery("seek", sent);
    }
    if transport >= 0 {
        let value = format!("{}", transport);
        if adapter(dir.as_str(), "send", value.as_str()) == "sent" { return delivery(command.as_str(), true); }
        let sent = native(bridge.as_str(), "send", value.as_str()) == "sent";
        return delivery(command.as_str(), sent);
    }
    if command == "volume" { println!("{{\"volume\":{}}}", volume(bridge.as_str())); }
    else if command == "caps" { println!("{}", caps(dir.as_str(), bridge.as_str())); }
    else if command == "watch" {
        let mut previous = String::new();
        while true {
            let line = now(dir.as_str(), bridge.as_str());
            if line != previous {
                println!("{}", line);
                previous = line;
            }
            unsafe { usleep(500000); }
        }
    } else {
        let line = now(dir.as_str(), bridge.as_str());
        if combined {
            let commands = caps(dir.as_str(), bridge.as_str());
            let scalar = volume(bridge.as_str());
            println!("{}", snapshot(line.as_str(), commands.as_str(), scalar.as_str()));
        } else { println!("{}", line); }
    }
    0
}

fn main() {
    let argv: Vec<String> = std::env::args();
    let status = dispatch(&argv);
    std::process::exit(status);
}

#[test]
fn command_codes() {
    assert_eq!(code("play"), 0);
    assert_eq!(code("pause"), 1);
    assert_eq!(code("toggle"), 2);
    assert_eq!(code("play-pause"), 2);
    assert_eq!(code("next"), 4);
    assert_eq!(code("previous"), 5);
    assert_eq!(code("invalid"), -1);
}

#[test]
fn seek_limits() {
    assert_eq!(micros(0.0), 0);
    assert_eq!(micros(1.25), 1250000);
    assert_eq!(micros(0.0000006), 1);
    assert_eq!(micros(-0.01), -1);
    assert_eq!(micros(10000000000000.0), -1);
}

#[test]
fn numbers() {
    assert!(invalid_number("seek", "NaN").contains("finite"));
    assert!(invalid_number("seek", "-inf").contains("finite"));
    assert!(invalid_number("seek", "1e999").contains("finite"));
    assert!(invalid_number("seek", "abc").contains("needs a number"));
}

#[test]
fn capability_resolution() {
    assert_eq!(capabilities(false, ""), "{\"play_pause\":false,\"previous\":false,\"next\":false,\"like\":false,\"dislike\":false}");
    assert_eq!(capabilities(false, ",4,15,106,"), "{\"play_pause\":true,\"previous\":false,\"next\":true,\"like\":true,\"dislike\":false}");
    assert_eq!(capabilities(true, ""), "{\"play_pause\":true,\"previous\":true,\"next\":true,\"like\":true,\"dislike\":true}");
}

#[test]
fn video_urls() {
    assert_eq!(video_id("https://youtu.be/dQw4w9WgXcQ?t=4"), "dQw4w9WgXcQ");
    assert_eq!(video_id("https://www.youtube.com/watch?a=b&v=dQw4w9WgXcQ"), "dQw4w9WgXcQ");
    assert_eq!(video_id("http://m.youtube.com/shorts/aqz-KE-bpKQ"), "aqz-KE-bpKQ");
    assert_eq!(video_id("https://other.test/watch?v=dQw4w9WgXcQ"), "");
    assert_eq!(video_id(" dQw4w9WgXcQ "), "");
    assert_eq!(youtube("aqz-KE-bpKQ", "dQw4w9WgXcQ"), "null");
    assert_eq!(youtube("aqz-KE-bpKQ", ""), "\"aqz-KE-bpKQ\"");
}

#[test]
fn rejects_non_metadata() {
    assert_eq!(now_json("null", false), "null");
    assert_eq!(now_json("[]", true), "null");
    assert_eq!(now_json("{", true), "null");
    assert_eq!(now_json("{\"playing\":true,\"title\":\"  \"}", true), "null");
}

#[test]
fn direct_mapping() {
    let line = now_json("{\"title\":\"X\",\"is_playing\":false,\"pid\":0,\"duration_seconds\":-1,\"elapsed_seconds\":\"bad\"}", false);
    assert!(line.contains("\"title\":\"X\""));
    assert!(line.contains("\"is_playing\":false"));
    assert!(line.contains("\"pid\":null"));
    assert!(!line.contains("seconds"));
    assert!(std::json::parse(&line).is_ok());
}

#[test]
fn adapter_mapping() {
    let line = now_json("{\"artist\":\" Queen \",\"playbackRate\":1,\"elapsedTimeNow\":-1,\"elapsedTime\":42.5,\"artworkData\":\"QUJD\",\"artworkMimeType\":\"image/jpeg\",\"supportsIsLiked\":true}", true);
    assert!(line.contains("\"artist\":\"Queen\""));
    assert!(line.contains("\"elapsed_seconds\":42.5"));
    assert!(line.contains("\"is_playing\":true"));
    assert!(line.contains("\"supports_like\":true"));
    assert!(line.contains("data:image/jpeg;base64,QUJD"));
    assert!(std::json::parse(&line).is_ok());
}

#[test]
fn adapter_invalid_fields() {
    let line = now_json("{\"mediaType\":2,\"playing\":false,\"playbackRate\":1,\"processIdentifier\":2147483648,\"artworkData\":\"QUJD\",\"artworkMimeType\":\"text/plain\"}", true);
    assert!(line.contains("\"artwork_data_url\":null"));
    assert!(line.contains("\"pid\":null"));
    assert!(line.contains("\"is_playing\":false"));
}

#[test]
fn escaping() {
    assert_eq!(quote("A\n\"é\"\\B"), "\"A\\n\\\"é\\\"\\\\B\"");
}

#[test]
fn independent_snapshot_sources() {
    let line = snapshot("null", "{}", "0.5");
    assert_eq!(line, "{\"now_playing\":null,\"capabilities\":{},\"output_volume\":0.5}");
}
