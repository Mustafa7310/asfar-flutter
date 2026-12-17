//! إثبات المسار على سطح المكتب: صفحة ممسوحة ← نص عربي.
//!
//! الاستعمال: cargo run --release --example ocr -- <مجلد النماذج> <صورة>
use std::path::PathBuf;
use std::time::Instant;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("الاستعمال: ocr <مجلد النماذج> <صورة PNG أو JPEG>");
        std::process::exit(2);
    }
    let dir = PathBuf::from(&args[1]);
    let bytes = std::fs::read(&args[2]).expect("قراءة الصورة");
    let t0 = Instant::now();
    let mut engine = waraqa_ffi::open(&dir, None, true).expect("فتح المحرك");
    let open_ms = t0.elapsed().as_millis();
    let t1 = Instant::now();
    let text = waraqa_ffi::page_text(&mut engine, &bytes).expect("قراءة الصفحة");
    let ocr_ms = t1.elapsed().as_millis();
    println!("--- فتح المحرك: {open_ms} مللي، قراءة الصفحة: {ocr_ms} مللي، الصورة: {} بايت", bytes.len());
    println!("--- النص ---");
    println!("{text}");
    println!("--- عدد الأحرف: {} ---", text.chars().count());
}
