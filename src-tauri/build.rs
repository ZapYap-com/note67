fn main() {
    // Link macOS frameworks for ScreenCaptureKit system audio capture
    #[cfg(target_os = "macos")]
    {
        println!("cargo:rustc-link-lib=framework=CoreMedia");
        println!("cargo:rustc-link-lib=framework=ScreenCaptureKit");
    }

    let mut attributes = tauri_build::Attributes::new();
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let target_env = std::env::var("CARGO_CFG_TARGET_ENV").unwrap_or_default();
    if target_os == "macos" {
        link_clang_runtime();
    }
    if target_os == "windows" && target_env == "msvc" {
        // tauri-build embeds its app manifest (Common Controls v6, which
        // Tauri's dialogs need) in the app only. Test executables linked
        // without it can't start (STATUS_ENTRYPOINT_NOT_FOUND), so the linker
        // embeds the same manifest, copied from tauri-build, in every
        // executable instead.
        let manifest =
            std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("windows-app-manifest.xml");
        println!("cargo:rerun-if-changed={}", manifest.display());
        println!("cargo:rustc-link-arg=/MANIFEST:EMBED");
        println!("cargo:rustc-link-arg=/MANIFESTINPUT:{}", manifest.display());
        attributes = attributes
            .windows_attributes(tauri_build::WindowsAttributes::new_without_app_manifest());
    }

    if let Err(error) = tauri_build::try_build(attributes) {
        println!("{error:#}");
        std::process::exit(1);
    }
}

/// whisper.cpp's Metal code guards newer APIs with `@available`, and when the
/// app is built for an older macOS than the SDK (tauri.conf.json sets 10.15,
/// so arm64 builds for 11.0) clang turns each guard into a call to
/// `__isPlatformVersionAtLeast`. That lives in clang's runtime library,
/// libclang_rt.osx.a, which clang adds to every link itself but rustc leaves
/// out (it links with -nodefaultlibs). Without it the release build fails with
/// an undefined symbol; builds that target the running macOS never call it.
fn link_clang_runtime() {
    let output = std::process::Command::new("xcrun")
        .args(["--sdk", "macosx", "clang", "--print-runtime-dir"])
        .output();
    let dir = match output {
        Ok(out) if out.status.success() => {
            String::from_utf8_lossy(&out.stdout).trim().to_string()
        }
        _ => {
            println!("cargo:warning=xcrun clang --print-runtime-dir failed; not linking libclang_rt.osx.a");
            return;
        }
    };
    if !std::path::Path::new(&dir).join("libclang_rt.osx.a").exists() {
        println!("cargo:warning=no libclang_rt.osx.a in {dir}; not linking it");
        return;
    }
    println!("cargo:rustc-link-search=native={dir}");
    println!("cargo:rustc-link-lib=static=clang_rt.osx");
}
