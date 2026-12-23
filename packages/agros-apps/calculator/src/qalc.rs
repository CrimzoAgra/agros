//! libqalculate through qalc.cpp: `init()` once, then `eval()` gives the result or the error, as text.

use std::ffi::{CStr, CString, c_char, c_int};

unsafe extern "C" {
    fn agros_qalc_init();
    fn agros_qalc_eval(expr: *const c_char, msecs: c_int, degrees: c_int, inbase: c_int, outbase: c_int,
        out: *mut *mut c_char) -> c_int;
    fn agros_qalc_free(s: *mut c_char);
    fn agros_qalc_decimal_point() -> *const c_char;
}

pub fn init() {
    unsafe { agros_qalc_init() }
}

/// How a sum is read and written: angles in degrees or radians, and the base numbers are typed in and shown in
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Opts {
    pub degrees: bool,
    pub inbase: i32,
    pub outbase: i32,
}
pub const DECIMAL: Opts = Opts { degrees: true, inbase: 10, outbase: 10 };

/// The result of `expr`, or libqalculate's error; giving up after `msecs`. Only after `init()`
pub fn eval(expr: &str, msecs: i32, o: Opts) -> Result<String, String> {
    let Ok(c) = CString::new(expr) else { return Err(String::new()) }; // (a NUL typed in: nothing to work out)
    let mut out = std::ptr::null_mut();
    let rc = unsafe { agros_qalc_eval(c.as_ptr(), msecs, o.degrees as c_int, o.inbase, o.outbase, &mut out) };
    let text = if out.is_null() {
        String::new()
    } else {
        let s = unsafe { CStr::from_ptr(out) }.to_string_lossy().into_owned();
        unsafe { agros_qalc_free(out) };
        s
    };
    if rc == 0 { Ok(text) } else { Err(text) }
}

/// The decimal sign libqalculate reads and writes in this language. Only after `init()`
pub fn decimal_point() -> String {
    unsafe { CStr::from_ptr(agros_qalc_decimal_point()) }.to_string_lossy().into_owned()
}

#[cfg(test)]
mod tests {
    use super::{DECIMAL, Opts, eval};

    #[test]
    fn works_out_sums_in_every_mode_and_reports_errors() {
        super::init();
        assert_eq!(eval("2 + 2 * 3", 2000, DECIMAL), Ok("8".into()));
        assert_eq!(eval("sqrt(16)", 2000, DECIMAL), Ok("4".into()));
        assert_eq!(eval("x + 1 = 3", 2000, DECIMAL), Ok("x = 2".into()));
        assert_eq!(eval("sqrt(", 2000, DECIMAL), Err("You need at least 1 argument (Value) in function sqrt().".into()));
        // (one test: libqalculate's one calculator isn't for two threads at once, as tests run)
        // Scientific's angles, Programmer's bases and operators
        assert_eq!(eval("sin(90)", 2000, DECIMAL), Ok("1".into()));
        assert_eq!(eval("cos(π)", 2000, Opts { degrees: false, ..DECIMAL }), Ok("−1".into()));
        let hex = Opts { degrees: true, inbase: 16, outbase: 16 };
        assert_eq!(eval("FF + 1", 2000, hex), Ok("100".into()));
        assert_eq!(eval("FF", 2000, Opts { outbase: 10, ..hex }), Ok("255".into()));
        assert_eq!(eval("12 & 10", 2000, DECIMAL), Ok("8".into()));
        assert_eq!(eval("12 xor 10", 2000, DECIMAL), Ok("6".into()));
        assert_eq!(eval("1 << 4", 2000, DECIMAL), Ok("16".into()));
        assert_eq!(eval("10 mod 3", 2000, DECIMAL), Ok("1".into()));
        assert_eq!(eval("1010", 2000, Opts { degrees: true, inbase: 2, outbase: 10 }), Ok("10".into()));
    }
}
