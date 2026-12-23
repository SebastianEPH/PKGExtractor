//! Motor de PKG Extractor. Responde siempre en JSON por stdout.
//!   pkg-engine inspect <archivo.pkg>
//!   pkg-engine extract <archivo.pkg> <carpeta>

use base64::{Engine, engine::general_purpose::STANDARD};
use orbis_pfs::directory::{DirEntry, Directory};
use orbis_pfs::file::File as PfsFile;
use orbis_pkg::Pkg;
use orbis_pkg_util::{PkgExtractor, SilentProgress};
use rayon::prelude::*;
use serde_json::{Map, Value, json};
use std::fs;
use std::io::{ErrorKind, Write};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::Duration;

type Res<T> = Result<T, String>;

const PARAM_SFO: u32 = 0x1000;
const ICON0_PNG: u32 = 0x1200;

fn emit(value: Value) {
    let mut out = std::io::stdout().lock();
    // Si la app se cerró, no tiene sentido seguir extrayendo.
    if writeln!(out, "{value}").and_then(|_| out.flush()).is_err() {
        std::process::exit(1);
    }
}

fn main() {
    std::panic::set_hook(Box::new(|info| {
        emit(json!({ "error": format!("PKG dañado o no compatible ({info})") }));
        std::process::exit(1);
    }));
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    let command = args.first().and_then(|a| a.to_str());
    let result = match (command, args.len()) {
        (Some("inspect"), 2) => inspect(Path::new(&args[1])),
        (Some("extract"), 3) => extract(Path::new(&args[1]), Path::new(&args[2])),
        _ => Err("uso: pkg-engine inspect <pkg> | extract <pkg> <carpeta>".into()),
    };
    if let Err(error) = result {
        emit(json!({ "error": error }));
        std::process::exit(1);
    }
}

macro_rules! open {
    ($path:expr) => {
        // SAFETY: el PKG solo se lee; no debe modificarse mientras está abierto.
        unsafe { orbis_pkg_util::open_pkg($path) }
            .map_err(|e| format!("No es un PKG de PS4 válido: {}", chain(&e)))?
    };
}

fn chain(error: &dyn std::error::Error) -> String {
    let mut text = error.to_string();
    let mut source = error.source();
    while let Some(e) = source {
        text = format!("{text}: {e}");
        source = e.source();
    }
    text
}

fn inspect(path: &Path) -> Res<()> {
    let pkg = open!(path);
    let sfo = entry(&pkg, PARAM_SFO).map(|d| parse_sfo(&d)).unwrap_or_default();
    let icon = entry(&pkg, ICON0_PNG).map(|d| STANDARD.encode(d));

    let mut files: Vec<Value> = Vec::new();
    for item in pkg.entries() {
        let (_, e) = item.map_err(|e| chain(&e))?;
        if let Some(p) = e.to_path("sce_sys") {
            files.push(json!({ "path": p.to_string_lossy(), "size": e.data_size() }));
        }
    }
    let mut warning = Value::Null;
    match content(&pkg) {
        Ok(list) => files.extend(
            list.iter().map(|(p, f)| json!({ "path": p, "size": f.len() })),
        ),
        Err(e) => warning = json!(e),
    }
    let header = pkg.header();
    emit(json!({
        "contentId": header.content_id().as_str(),
        "titleId": header.content_id().title_id(),
        "sfo": sfo,
        "icon": icon,
        "files": files,
        "warning": warning,
    }));
    Ok(())
}

fn extract(path: &Path, output: &Path) -> Res<()> {
    let pkg = open!(path);
    let files = content(&pkg)?;
    let total: u64 = files.iter().map(|(_, f)| f.len()).sum();

    PkgExtractor::new(&pkg, SilentProgress, true)
        .extract_entries(output.join("sce_sys"))
        .map_err(|e| chain(&e))?;

    let done = AtomicU64::new(0);
    let finished = AtomicBool::new(false);
    std::thread::scope(|scope| {
        scope.spawn(|| {
            while !finished.load(Ordering::Relaxed) {
                emit(json!({ "done": done.load(Ordering::Relaxed), "total": total }));
                std::thread::sleep(Duration::from_millis(150));
            }
        });
        let result = files
            .par_iter()
            .try_for_each(|(name, file)| write_file(file, &output.join(name), &done));
        finished.store(true, Ordering::Relaxed);
        result
    })?;
    emit(json!({ "done": total, "total": total, "finished": true }));
    Ok(())
}

fn write_file(file: &PfsFile, path: &Path, done: &AtomicU64) -> Res<()> {
    let fail = |e: std::io::Error| format!("{}: {e}", path.display());
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(fail)?;
    }
    let mut dest = fs::File::create(path).map_err(fail)?;
    let mut buffer = vec![0u8; file.len().clamp(1, 4 << 20) as usize];
    let mut offset = 0u64;
    while offset < file.len() {
        match file.read_at(offset, &mut buffer) {
            Ok(0) => return Err(format!("{}: el PKG está incompleto", path.display())),
            Ok(n) => {
                dest.write_all(&buffer[..n]).map_err(fail)?;
                offset += n as u64;
                done.fetch_add(n as u64, Ordering::Relaxed);
            }
            Err(e) if e.kind() == ErrorKind::Interrupted => {}
            Err(e) => return Err(fail(e)),
        }
    }
    Ok(())
}

fn entry(pkg: &Pkg<impl AsRef<[u8]>>, id: u32) -> Option<Vec<u8>> {
    let (entry, _) = pkg.find_entry_raw(id).ok()?;
    pkg.entry_data(&entry).ok()
}

/// Archivos del juego: PFS externo (cifrado) -> pfs_image.dat -> PFS interno.
fn content<'a, R: AsRef<[u8]>>(pkg: &'a Pkg<R>) -> Res<Vec<(String, PfsFile<'a>)>> {
    let locked = |e: String| {
        format!("No se puede abrir el contenido: está cifrado (PKG oficial) o dañado. Detalle: {e}")
    };
    let image = pkg
        .get_pfs_image()
        .ok_or_else(|| locked("sin imagen PFS accesible".into()))?;
    let outer = orbis_pfs::open_slice(image.data, Some(image.ekpfs))
        .map_err(|e| locked(chain(&e)))?;
    let mut root = uroot(outer.root())?.open().map_err(|e| chain(&e))?;
    let Some(DirEntry::File(inner)) = root.remove(b"pfs_image.dat") else {
        return Err("El PKG no contiene pfs_image.dat".into());
    };
    let compressed = inner.is_compressed();
    let inner = inner.into_image();
    let pfs = if compressed {
        let pfsc = orbis_pfs::pfsc::PfscImage::open(inner).map_err(|e| chain(&e))?;
        orbis_pfs::open_image(pfsc)
    } else {
        orbis_pfs::open_image(inner)
    }
    .map_err(|e| chain(&e))?;

    let mut files = Vec::new();
    walk(uroot(pfs.root())?, "", &mut files)?;
    Ok(files)
}

fn uroot(root: Directory<'_>) -> Res<Directory<'_>> {
    match root.open().map_err(|e| chain(&e))?.remove(b"uroot") {
        Some(DirEntry::Directory(d)) => Ok(d),
        _ => Err("El PKG no contiene la carpeta uroot".into()),
    }
}

fn walk<'a>(dir: Directory<'a>, prefix: &str, out: &mut Vec<(String, PfsFile<'a>)>) -> Res<()> {
    for (name, item) in dir.open().map_err(|e| chain(&e))? {
        let name = String::from_utf8(name.to_vec()).map_err(|_| "Nombre de archivo no válido")?;
        // Un PKG manipulado no debe poder escribir fuera de la carpeta de salida.
        if !safe_name(&name) {
            return Err(format!("Nombre de archivo no permitido en el PKG: {name:?}"));
        }
        let path = if prefix.is_empty() { name } else { format!("{prefix}/{name}") };
        match item {
            DirEntry::Directory(d) => walk(d, &path, out)?,
            DirEntry::File(f) => out.push((path, f)),
            _ => {}
        }
    }
    Ok(())
}

fn safe_name(name: &str) -> bool {
    !name.is_empty() && name != "." && name != ".." && !name.contains(['/', '\0'])
}

/// Lee los textos de param.sfo (título, versión, categoría...).
fn parse_sfo(data: &[u8]) -> Map<String, Value> {
    let u16_at = |o: usize| Some(u16::from_le_bytes(data.get(o..o + 2)?.try_into().ok()?) as usize);
    let u32_at = |o: usize| Some(u32::from_le_bytes(data.get(o..o + 4)?.try_into().ok()?) as usize);
    let text = |bytes: &[u8]| {
        let end = bytes.iter().position(|b| *b == 0).unwrap_or(bytes.len());
        String::from_utf8_lossy(&bytes[..end]).into_owned()
    };
    let mut map = Map::new();
    if data.get(..4) != Some(b"\0PSF") {
        return map;
    }
    let (Some(keys), Some(values), Some(count)) = (u32_at(8), u32_at(12), u32_at(16)) else {
        return map;
    };
    for i in 0..count.min(1024) {
        let base = 20 + i * 16;
        let read = || {
            let key = text(data.get(keys + u16_at(base)?..)?);
            let start = values + u32_at(base + 12)?;
            let value = data.get(start..start + u32_at(base + 4)?)?;
            (u16_at(base + 2)? == 0x0204).then(|| (key, json!(text(value))))
        };
        if let Some((key, value)) = read() {
            map.insert(key, value);
        }
    }
    map
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_names_that_escape_the_output_folder() {
        for bad in ["", ".", "..", "../x", "/etc", "a/b", "a\0"] {
            assert!(!safe_name(bad), "{bad:?}");
        }
        assert!(safe_name("eboot.bin"));
        assert!(safe_name("..data"));
    }

    #[test]
    fn reads_sfo_text() {
        let mut d = b"\0PSF\x01\x01\0\0".to_vec();
        for n in [36u32, 44, 1] {
            d.extend(n.to_le_bytes());
        }
        d.extend(0u16.to_le_bytes());
        d.extend(0x0204u16.to_le_bytes());
        for n in [5u32, 8, 0] {
            d.extend(n.to_le_bytes());
        }
        d.extend(b"TITLE\0\0\0Demo\0\0\0\0");
        assert_eq!(parse_sfo(&d)["TITLE"], "Demo");
    }

    #[test]
    fn ignores_broken_sfo() {
        assert!(parse_sfo(b"").is_empty());
        assert!(parse_sfo(b"\0PSF\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff\xff").is_empty());
    }
}
