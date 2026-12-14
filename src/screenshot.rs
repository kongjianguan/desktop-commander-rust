use anyhow::{Context, Result, bail, ensure};
use base64::{Engine, engine::general_purpose::STANDARD};
use image::{DynamicImage, ImageEncoder};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::path::PathBuf;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DisplayInfo {
    pub id: u32,
    pub name: String,
    pub width: u32,
    pub height: u32,
    pub primary: bool,
    #[serde(skip)]
    #[cfg_attr(not(windows), allow(dead_code))]
    pub x: i32,
    #[serde(skip)]
    #[cfg_attr(not(windows), allow(dead_code))]
    pub y: i32,
}

#[cfg(target_os = "macos")]
mod imp {
    use super::*;

    #[link(name = "CoreGraphics", kind = "framework")]
    unsafe extern "C" {
        fn CGMainDisplayID() -> u32;
        fn CGGetActiveDisplayList(
            max_displays: u32,
            active_displays: *mut u32,
            display_count: *mut u32,
        ) -> i32;
        fn CGDisplayPixelsWide(display: u32) -> usize;
        fn CGDisplayPixelsHigh(display: u32) -> usize;
    }

    pub fn screen_capabilities() -> (bool, Vec<DisplayInfo>) {
        let mut count: u32 = 0;
        let mut ids = [0u32; 16];
        let err = unsafe { CGGetActiveDisplayList(16, ids.as_mut_ptr(), &mut count) };
        if err != 0 || count == 0 {
            return (false, Vec::new());
        }
        let main_id = unsafe { CGMainDisplayID() };
        let displays = ids[..count as usize]
            .iter()
            .enumerate()
            .map(|(idx, &cg_id)| {
                let w = unsafe { CGDisplayPixelsWide(cg_id) } as u32;
                let h = unsafe { CGDisplayPixelsHigh(cg_id) } as u32;
                DisplayInfo {
                    id: (idx + 1) as u32,
                    name: if cg_id == main_id {
                        format!("Display {} (Main)", idx + 1)
                    } else {
                        format!("Display {}", idx + 1)
                    },
                    width: w,
                    height: h,
                    primary: cg_id == main_id,
                    x: 0,
                    y: 0,
                }
            })
            .collect();
        (true, displays)
    }

    pub fn capture_raw(display_index: u32, displays: &[DisplayInfo]) -> Result<DynamicImage> {
        ensure!(
            display_index >= 1 && (display_index as usize) <= displays.len(),
            "Invalid display_id {display_index}; available displays: 1..={}",
            displays.len()
        );
        let tmp = tempfile::Builder::new().suffix(".png").tempfile()?;
        let path_str = tmp.path().to_string_lossy().to_string();
        let status = std::process::Command::new("/usr/sbin/screencapture")
            .args(["-x", "-t", "png", "-D", &display_index.to_string(), &path_str])
            .status()
            .context("Failed to execute screencapture")?;
        if !status.success() {
            bail!(
                "screencapture failed (exit {:?}). On macOS, grant Screen Recording permission to Desktop Commander in System Settings > Privacy & Security > Screen Recording.",
                status.code()
            );
        }
        let meta = std::fs::metadata(tmp.path())?;
        if meta.len() == 0 {
            bail!(
                "screencapture produced an empty file. Grant Screen Recording permission in System Settings > Privacy & Security > Screen Recording."
            );
        }
        image::open(tmp.path()).context("Failed to decode captured PNG")
    }
}

#[cfg(windows)]
mod imp {
    use super::*;
    use std::mem::{size_of, zeroed};
    use windows_sys::Win32::Foundation::{LPARAM, RECT};
    use windows_sys::Win32::Graphics::Gdi::{
        BI_RGB, BITMAPINFO, BITMAPINFOHEADER, BitBlt, CAPTUREBLT, CreateCompatibleBitmap,
        CreateCompatibleDC, DIB_RGB_COLORS, DeleteDC, DeleteObject, EnumDisplayMonitors,
        GetDC, GetDIBits, GetMonitorInfoW, HDC, HMONITOR, MONITORINFO, ReleaseDC, SRCCOPY,
        SelectObject,
    };
    use windows_sys::core::BOOL;

    const MONITORINFOF_PRIMARY: u32 = 1;

    unsafe extern "system" fn enum_proc(
        hmon: HMONITOR,
        _hdc: HDC,
        _rect: *mut RECT,
        data: LPARAM,
    ) -> BOOL {
        let list = unsafe { &mut *(data as *mut Vec<DisplayInfo>) };
        let mut info: MONITORINFO = unsafe { zeroed() };
        info.cbSize = size_of::<MONITORINFO>() as u32;
        if unsafe { GetMonitorInfoW(hmon, &mut info) } != 0 {
            let r = info.rcMonitor;
            let idx = (list.len() + 1) as u32;
            let primary = (info.dwFlags & MONITORINFOF_PRIMARY) != 0;
            list.push(DisplayInfo {
                id: idx,
                name: if primary {
                    format!("Display {idx} (Primary)")
                } else {
                    format!("Display {idx}")
                },
                width: (r.right - r.left).max(0) as u32,
                height: (r.bottom - r.top).max(0) as u32,
                primary,
                x: r.left,
                y: r.top,
            });
        }
        1
    }

    pub fn screen_capabilities() -> (bool, Vec<DisplayInfo>) {
        let mut list = Vec::new();
        let ok = unsafe {
            EnumDisplayMonitors(
                std::ptr::null_mut(),
                std::ptr::null(),
                Some(enum_proc),
                &mut list as *mut Vec<DisplayInfo> as LPARAM,
            )
        };
        if ok == 0 || list.is_empty() {
            return (false, Vec::new());
        }
        (true, list)
    }

    pub fn capture_raw(display_index: u32, displays: &[DisplayInfo]) -> Result<DynamicImage> {
        let disp = displays
            .iter()
            .find(|d| d.id == display_index)
            .with_context(|| format!("Invalid display_id {display_index}; available: 1..={}", displays.len()))?;
        let w = disp.width as i32;
        let h = disp.height as i32;
        ensure!(w > 0 && h > 0, "Selected display has zero dimensions");

        unsafe {
            let screen_dc = GetDC(std::ptr::null_mut());
            ensure!(!screen_dc.is_null(), "GetDC(0) failed (session may be locked or headless)");
            let mem_dc = CreateCompatibleDC(screen_dc);
            if mem_dc.is_null() {
                ReleaseDC(std::ptr::null_mut(), screen_dc);
                bail!("CreateCompatibleDC failed");
            }
            let bmp = CreateCompatibleBitmap(screen_dc, w, h);
            if bmp.is_null() {
                DeleteDC(mem_dc);
                ReleaseDC(std::ptr::null_mut(), screen_dc);
                bail!("CreateCompatibleBitmap failed");
            }
            let old = SelectObject(mem_dc, bmp);
            let blt_ok = BitBlt(mem_dc, 0, 0, w, h, screen_dc, disp.x, disp.y, SRCCOPY | CAPTUREBLT);
            if blt_ok == 0 {
                SelectObject(mem_dc, old);
                DeleteObject(bmp);
                DeleteDC(mem_dc);
                ReleaseDC(std::ptr::null_mut(), screen_dc);
                bail!("BitBlt failed (desktop may be locked or protected)");
            }

            let mut bmi: BITMAPINFO = zeroed();
            bmi.bmiHeader.biSize = size_of::<BITMAPINFOHEADER>() as u32;
            bmi.bmiHeader.biWidth = w;
            bmi.bmiHeader.biHeight = -h; // top-down
            bmi.bmiHeader.biPlanes = 1;
            bmi.bmiHeader.biBitCount = 32;
            bmi.bmiHeader.biCompression = BI_RGB;

            let mut buf = vec![0u8; (w as usize) * (h as usize) * 4];
            let rows = GetDIBits(
                mem_dc,
                bmp,
                0,
                h as u32,
                buf.as_mut_ptr() as *mut _,
                &mut bmi,
                DIB_RGB_COLORS,
            );
            SelectObject(mem_dc, old);
            DeleteObject(bmp);
            DeleteDC(mem_dc);
            ReleaseDC(std::ptr::null_mut(), screen_dc);

            ensure!(rows != 0, "GetDIBits failed");
            for px in buf.chunks_exact_mut(4) {
                px.swap(0, 2); // BGRA -> RGBA
                px[3] = 255;
            }
            let rgba = image::RgbaImage::from_raw(w as u32, h as u32, buf)
                .context("Failed to construct RGBA image")?;
            Ok(DynamicImage::ImageRgba8(rgba))
        }
    }
}

#[cfg(all(unix, not(target_os = "macos"), not(target_os = "android")))]
mod imp {
    use super::*;

    pub fn screen_capabilities() -> (bool, Vec<DisplayInfo>) {
        let has_x11 = std::env::var_os("DISPLAY").is_some_and(|v| !v.is_empty());
        let has_wayland = std::env::var_os("WAYLAND_DISPLAY").is_some_and(|v| !v.is_empty());
        if !has_x11 && !has_wayland {
            return (false, Vec::new());
        }
        (
            true,
            vec![DisplayInfo {
                id: 1,
                name: if has_wayland {
                    "Wayland Display".into()
                } else {
                    "X11 Display".into()
                },
                width: 0,
                height: 0,
                primary: true,
                x: 0,
                y: 0,
            }],
        )
    }

    pub fn capture_raw(_display_index: u32, _displays: &[DisplayInfo]) -> Result<DynamicImage> {
        let tmp = tempfile::Builder::new().suffix(".png").tempfile()?;
        let path_str = tmp.path().to_string_lossy().to_string();
        let has_wayland = std::env::var_os("WAYLAND_DISPLAY").is_some_and(|v| !v.is_empty());
        let candidates: &[(&str, &[&str])] = if has_wayland {
            &[("grim", &["-t", "png"]), ("scrot", &[]), ("import", &["-window", "root"])]
        } else {
            &[("scrot", &[]), ("maim", &[]), ("import", &["-window", "root"]), ("grim", &["-t", "png"])]
        };
        let mut last_err = String::new();
        for (cmd, args) in candidates {
            let mut c = std::process::Command::new(cmd);
            c.args(*args).arg(&path_str);
            match c.status() {
                Ok(st) if st.success() => {
                    if let Ok(img) = image::open(tmp.path()) {
                        return Ok(img);
                    }
                }
                Ok(st) => last_err = format!("{cmd} exited {:?}", st.code()),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
                Err(e) => last_err = format!("{cmd}: {e}"),
            }
        }
        bail!(
            "No working Linux screenshot tool found (tried grim/scrot/maim/import). Last error: {}",
            if last_err.is_empty() { "none installed" } else { &last_err }
        )
    }
}

#[cfg(target_os = "android")]
mod imp {
    use super::*;

    pub fn screen_capabilities() -> (bool, Vec<DisplayInfo>) {
        let ok = std::path::Path::new("/system/bin/screencap").exists();
        if !ok {
            return (false, Vec::new());
        }
        (
            true,
            vec![DisplayInfo {
                id: 1,
                name: "Android Display".into(),
                width: 0,
                height: 0,
                primary: true,
                x: 0,
                y: 0,
            }],
        )
    }

    pub fn capture_raw(_display_index: u32, _displays: &[DisplayInfo]) -> Result<DynamicImage> {
        let out = std::process::Command::new("/system/bin/screencap")
            .arg("-p")
            .output()
            .context("Failed to execute screencap")?;
        ensure!(out.status.success(), "screencap failed (may require root/shell permission)");
        image::load_from_memory(&out.stdout).context("Failed to decode screencap PNG")
    }
}

pub fn screen_capabilities() -> (bool, Vec<DisplayInfo>) {
    imp::screen_capabilities()
}

pub async fn capture(args: &Value, save_path: Option<PathBuf>) -> Result<Value> {
    let args = args.clone();
    tokio::task::spawn_blocking(move || capture_sync(&args, save_path))
        .await
        .context("Screenshot task panicked")?
}

fn capture_sync(args: &Value, save_path: Option<PathBuf>) -> Result<Value> {
    let (has_screen, displays) = screen_capabilities();
    ensure!(has_screen && !displays.is_empty(), "This device has no screen or display available");

    let default_id = displays.iter().find(|d| d.primary).map(|d| d.id).unwrap_or(1);
    let display_id = args["display_id"].as_u64().map(|v| v as u32).unwrap_or(default_id);
    let max_width = args["max_width"].as_u64().unwrap_or(1600) as u32;
    let format = args["format"].as_str().unwrap_or("jpeg").to_ascii_lowercase();
    ensure!(format == "jpeg" || format == "png", "Unsupported format '{format}', expected 'jpeg' or 'png'");
    let quality = args["quality"].as_u64().unwrap_or(80).clamp(1, 100) as u8;

    let img = imp::capture_raw(display_id, &displays)?;
    let orig_w = img.width();
    let orig_h = img.height();

    let resized = if max_width > 0 && orig_w > max_width {
        let new_h = ((orig_h as f64) * (max_width as f64) / (orig_w as f64)).round().max(1.0) as u32;
        img.resize_exact(max_width, new_h, image::imageops::FilterType::Triangle)
    } else {
        img
    };
    let out_w = resized.width();
    let out_h = resized.height();

    let mut encoded = Vec::new();
    let mime = if format == "png" {
        image::codecs::png::PngEncoder::new(&mut encoded).write_image(
            resized.to_rgba8().as_raw(),
            out_w,
            out_h,
            image::ExtendedColorType::Rgba8,
        )?;
        "image/png"
    } else {
        image::codecs::jpeg::JpegEncoder::new_with_quality(&mut encoded, quality).write_image(
            resized.to_rgb8().as_raw(),
            out_w,
            out_h,
            image::ExtendedColorType::Rgb8,
        )?;
        "image/jpeg"
    };

    let mut saved_str = None;
    if let Some(ref sp) = save_path {
        if let Some(parent) = sp.parent() {
            std::fs::create_dir_all(parent)?;
        }
        std::fs::write(sp, &encoded)?;
        saved_str = Some(sp.to_string_lossy().to_string());
    }

    let b64 = STANDARD.encode(&encoded);
    let summary = format!(
        "Captured display {display_id} ({orig_w}x{orig_h} -> {out_w}x{out_h}, {format}, {} KB){}",
        encoded.len() / 1024,
        saved_str
            .as_ref()
            .map(|p| format!(", saved to {p}"))
            .unwrap_or_default()
    );

    Ok(json!({
        "content": [
            { "type": "image", "data": b64, "mimeType": mime },
            { "type": "text", "text": summary }
        ],
        "structuredContent": {
            "displayId": display_id,
            "originalWidth": orig_w,
            "originalHeight": orig_h,
            "width": out_w,
            "height": out_h,
            "format": format,
            "mimeType": mime,
            "bytes": encoded.len(),
            "savedPath": saved_str,
            "displays": displays
        }
    }))
}
