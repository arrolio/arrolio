use std::env;
use std::fs;
use std::path::Path;

fn diag(msg: String) {
    println!("cargo:warning=DIAG {msg}");
}

fn main() {
    // MRI loadables on macOS resolve ruby symbols from the host process
    // at load time; cargo's cdylib link defaults to failing on undefined
    // symbols, so the flag must come from the top-level package.
    if cfg!(target_os = "macos") {
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
    }
    println!("cargo:rerun-if-changed=build.rs");

    let out_dir = env::var("OUT_DIR").unwrap_or_default();
    let target = env::var("TARGET").unwrap_or_default();
    let slug = target.replace('-', "_");
    diag(format!(
        "target={target} env_CC={:?} env_CC_t={:?} env_AR={:?} env_AR_t={:?} RUBY={:?} RBCONFIG_CC={:?} RBCONFIG_AR={:?}",
        env::var("CC").ok(),
        env::var(format!("CC_{slug}")).ok(),
        env::var("AR").ok(),
        env::var(format!("AR_{slug}")).ok(),
        env::var("RUBY").ok(),
        env::var("RBCONFIG_CC").ok(),
        env::var("RBCONFIG_AR").ok(),
    ));

    for t in ["aarch64-apple-darwin-cc", "aarch64-apple-darwin-clang", "aarch64-apple-darwin-ar", "aarch64-apple-darwin-ranlib"] {
        let script = format!("p=$(command -v {t} 2>&1); echo path=$p; ls -ld \"$p\" 2>&1 | head -1; head -c 100 \"$p\" 2>/dev/null | tr '\\n' '~'");
        if let Ok(o) = std::process::Command::new("sh").arg("-c").arg(&script).output() {
            diag(format!("probe {t}: {}", String::from_utf8_lossy(&o.stdout)));
        }
    }
    for (label, cmd) in [
        ("cc_tool", format!("{}", env::var(format!("CC_{}", target.replace('-', "_"))).unwrap_or_else(|_| "cc".into()))),
        ("ar_tool", format!("{}", env::var(format!("AR_{}", target.replace('-', "_"))).unwrap_or_else(|_| "ar".into()))),
    ] {
        let mut parts = cmd.split_whitespace();
        let prog = parts.next().unwrap_or("");
        let res = std::process::Command::new(prog).arg("--version").output();
        match res {
            Ok(o) => diag(format!("{label}={cmd} spawn_ok status={:?} out={:?}", o.status.code(), String::from_utf8_lossy(&o.stdout).lines().next().unwrap_or(""))),
            Err(e) => diag(format!("{label}={cmd} spawn_err={e}")),
        }
    }
    if let Ok(cargo) = env::var("CARGO") {
        if let Ok(o) = std::process::Command::new(cargo).arg("--version").output() {
            diag(format!("cargo={}", String::from_utf8_lossy(&o.stdout).trim()));
        }
    }
    let out = Path::new(&out_dir);
    // Walk up to the profile dir (the directory called "build"'s parent).
    let mut profile_dir = out.parent();
    let mut found_profile = None;
    while let Some(p) = profile_dir {
        if p.file_name().map(|n| n == "build").unwrap_or(false) {
            found_profile = p.parent();
            break;
        }
        profile_dir = p.parent();
    }
    if let Some(profile_dir) = found_profile {
        let build_dir = profile_dir.join("build");
        if let Ok(rd) = fs::read_dir(&build_dir) {
            let mut cc_dirs = Vec::new();
            for e in rd.flatten() {
                let name = e.file_name().to_string_lossy().into_owned();
                if name.starts_with("rb-sys-") {
                    cc_dirs.push(e.path().join("out").join("cc"));
                } else if name == "rb-sys" {
                    if let Ok(rd2) = fs::read_dir(e.path()) {
                        for e2 in rd2.flatten() {
                            cc_dirs.push(e2.path().join("out").join("cc"));
                        }
                    }
                }
            }
            diag(format!("build_dir={} cc_dirs={:?}", build_dir.display(), cc_dirs));
            for cc in cc_dirs {
                if let Ok(entries) = fs::read_dir(&cc) {
                    for f in entries.flatten() {
                        let p = f.path();
                        let meta = fs::metadata(&p).map(|m| m.len()).unwrap_or(0);
                        let mut head = Vec::new();
                        if let Ok(bytes) = fs::read(&p) {
                            head = bytes[..bytes.len().min(240)].to_vec();
                        }
                        let magic: String = head.iter().take(8).map(|b| format!("{:02x}", b)).collect();
                        let head_str: String = head
                            .iter()
                            .map(|b| if b.is_ascii_graphic() || *b == b' ' { *b as char } else { '.' })
                            .collect();
                        diag(format!("cc={} file={} size={} magic={} head={:?}", cc.display(), p.file_name().unwrap().to_string_lossy(), meta, magic, head_str));
                    }
                } else {
                    diag(format!("cc_missing={}", cc.display()));
                }
            }
        }
    }
}
