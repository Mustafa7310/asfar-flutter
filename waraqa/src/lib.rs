//! واجهة C لمحرك «ورقة»: قراءة صفحة ممسوحة عربية إلى نص، بلا اتصال وبلا مفتاح.
//!
//! الكريت المنشور `waraqa` يقوم بالكشف عن السطور وقراءتها وترتيب القراءة العربية؛
//! وهذه الطبقة تُعرّضه لدالة `dart:ffi` في التطبيق: فتح المحرك من مجلد النماذج،
//! ثم نص الصفحة أو سطورها بصناديقها، ثم الإغلاق.

use std::cell::RefCell;
use std::ffi::{c_char, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};

use waraqa::{InferenceOptions, Model, Waraqa};

thread_local! {
    static LAST_ERROR: RefCell<Option<CString>> = const { RefCell::new(None) };
}

fn set_error(msg: impl Into<String>) {
    let text = msg.into().replace('\0', " ");
    let c = CString::new(text).unwrap_or_default();
    LAST_ERROR.with(|e| *e.borrow_mut() = Some(c));
}

fn clear_error() {
    LAST_ERROR.with(|e| *e.borrow_mut() = None);
}

/// محرّك مفتوح: النموذج محمّل والسطور جاهزة للكشف.
pub struct Engine {
    inner: Waraqa,
    model_dir: PathBuf,
}

/// فتح المحرّك من مجلد نماذج موثّق (v1-int8.onnx و lines.onnx).
///
/// `runtime` مسار مكتبة onnxruntime المشتركة على الجهاز؛ فارغ يعني أن يبحث
/// المحرّك عنها بنفسه (على سطح المكتب عبر ORT_DYLIB_PATH أو بجوار البرنامج).
pub fn open(model_dir: &Path, runtime: Option<&Path>, int8: bool) -> Result<Engine, String> {
    let model = if int8 { Model::V1Int8 } else { Model::V1 };
    let options = InferenceOptions::default();
    let inner = match runtime {
        Some(path) => Waraqa::load_with_runtime(model, model_dir, path, &options),
        None => Waraqa::load(model, model_dir, &options),
    }
    .map_err(|e| e.to_string())?;
    Ok(Engine { inner, model_dir: model_dir.to_path_buf() })
}

/// نص الصفحة كاملًا، سطرًا لكل سطر، بترتيب القراءة العربية.
pub fn page_text(engine: &mut Engine, bytes: &[u8]) -> Result<String, String> {
    let page = recognize(engine, bytes)?;
    Ok(page.text())
}

/// سطور الصفحة مع صناديقها وثقتها، بصيغة JSON صغيرة يفكّها التطبيق.
pub fn page_lines_json(engine: &mut Engine, bytes: &[u8]) -> Result<String, String> {
    let page = recognize(engine, bytes)?;
    let mut out = String::with_capacity(1024 + page.lines.len() * 128);
    out.push_str(&format!("{{\"width\":{},\"height\":{},\"rotation\":{},\"lines\":[", page.width, page.height, page.rotation));
    for (i, line) in page.lines.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push_str(&format!(
            "{{\"x0\":{:.1},\"y0\":{:.1},\"x1\":{:.1},\"y1\":{:.1},\"conf\":{:.4},\"text\":{}}}",
            line.bounds.x0,
            line.bounds.y0,
            line.bounds.x1,
            line.bounds.y1,
            line.confidence,
            json_string(&line.text)
        ));
    }
    out.push_str("]}");
    Ok(out)
}

fn recognize(engine: &mut Engine, bytes: &[u8]) -> Result<waraqa::PageResult, String> {
    let image = image::load_from_memory(bytes).map_err(|e| format!("تعذر قراءة صورة الصفحة: {e}"))?;
    engine.inner.recognize_page(&image).map_err(|e| e.to_string())
}

/// تهريب نص JSON: علامات التنصيص والشرطة المائلة والتحكم.
fn json_string(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 2);
    out.push('"');
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

fn c_path(ptr: *const c_char) -> Result<PathBuf, String> {
    if ptr.is_null() {
        return Err("مسار فارغ".into());
    }
    let s = unsafe { CStr::from_ptr(ptr) }.to_str().map_err(|e| e.to_string())?;
    Ok(PathBuf::from(s))
}

fn into_c(s: String) -> *mut c_char {
    CString::new(s.replace('\0', " ")).map(|c| c.into_raw()).unwrap_or(std::ptr::null_mut())
}

/// إصدار محرك ورقة كما يعرفه الكريت.
#[no_mangle]
pub extern "C" fn waraqa_engine_version() -> *mut c_char {
    into_c(env!("CARGO_PKG_VERSION").to_string())
}

/// آخر خطأ بالعربية، أو مؤشر فارغ إن لم يكن هناك خطأ. يملكه المستدعي ويحرره.
#[no_mangle]
pub extern "C" fn waraqa_last_error() -> *mut c_char {
    LAST_ERROR.with(|e| e.borrow().as_ref().map(|c| c.clone().into_raw()).unwrap_or(std::ptr::null_mut()))
}

/// يحرر نصًّا أعادته هذه المكتبة.
#[no_mangle]
pub extern "C" fn waraqa_free_string(p: *mut c_char) {
    if p.is_null() {
        return;
    }
    unsafe {
        drop(CString::from_raw(p));
    }
}

/// يفتح المحرّك. يعيد مؤشرًا فارغًا عند الفشل، والسبب في `waraqa_last_error`.
#[no_mangle]
pub extern "C" fn waraqa_open(model_dir: *const c_char, runtime: *const c_char, int8: i32) -> *mut Engine {
    clear_error();
    let dir = match c_path(model_dir) {
        Ok(p) => p,
        Err(e) => {
            set_error(e);
            return std::ptr::null_mut();
        }
    };
    let runtime = if runtime.is_null() {
        None
    } else {
        match c_path(runtime) {
            Ok(p) => Some(p),
            Err(e) => {
                set_error(e);
                return std::ptr::null_mut();
            }
        }
    };
    match catch_unwind(AssertUnwindSafe(|| open(&dir, runtime.as_deref(), int8 != 0))) {
        Ok(Ok(engine)) => Box::into_raw(Box::new(engine)),
        Ok(Err(e)) => {
            set_error(e);
            std::ptr::null_mut()
        }
        Err(_) => {
            set_error("انهيار داخلي في محرك ورقة");
            std::ptr::null_mut()
        }
    }
}

/// يغلق المحرّك ويحرر ذاكرته.
#[no_mangle]
pub extern "C" fn waraqa_close(engine: *mut Engine) {
    if engine.is_null() {
        return;
    }
    unsafe {
        drop(Box::from_raw(engine));
    }
}

/// نص صفحة كاملة من بايتات صورة (PNG أو JPEG). يملك المستدعي النص ويحرره.
#[no_mangle]
pub extern "C" fn waraqa_page_text(engine: *mut Engine, bytes: *const u8, len: usize) -> *mut c_char {
    clear_error();
    if engine.is_null() || bytes.is_null() || len == 0 {
        set_error("محرك غير مفتوح أو صورة فارغة");
        return std::ptr::null_mut();
    }
    let data = unsafe { std::slice::from_raw_parts(bytes, len) };
    let engine = unsafe { &mut *engine };
    match catch_unwind(AssertUnwindSafe(|| page_text(engine, data))) {
        Ok(Ok(text)) => into_c(text),
        Ok(Err(e)) => {
            set_error(e);
            std::ptr::null_mut()
        }
        Err(_) => {
            set_error("انهيار داخلي في قراءة الصفحة");
            std::ptr::null_mut()
        }
    }
}

/// سطور الصفحة بصناديقها كـJSON. يملك المستدعي النص ويحرره.
#[no_mangle]
pub extern "C" fn waraqa_page_lines(engine: *mut Engine, bytes: *const u8, len: usize) -> *mut c_char {
    clear_error();
    if engine.is_null() || bytes.is_null() || len == 0 {
        set_error("محرك غير مفتوح أو صورة فارغة");
        return std::ptr::null_mut();
    }
    let data = unsafe { std::slice::from_raw_parts(bytes, len) };
    let engine = unsafe { &mut *engine };
    match catch_unwind(AssertUnwindSafe(|| page_lines_json(engine, data))) {
        Ok(Ok(json)) => into_c(json),
        Ok(Err(e)) => {
            set_error(e);
            std::ptr::null_mut()
        }
        Err(_) => {
            set_error("انهيار داخلي في قراءة السطور");
            std::ptr::null_mut()
        }
    }
}

/// مجلد النماذج الذي فُتح به المحرك (للتشخيص في السجل).
#[no_mangle]
pub extern "C" fn waraqa_model_dir(engine: *mut Engine) -> *mut c_char {
    if engine.is_null() {
        return std::ptr::null_mut();
    }
    let engine = unsafe { &*engine };
    into_c(engine.model_dir.display().to_string())
}
