//! HarmonyOS NEXT NAPI + XComponent bridge for OhmyKitty.

use napi_derive_ohos::napi;
use ohmykitty_engine::{ENGINE_VERSION, SessionEngine};

/// Smoke-test NAPI export: returns the engine version string to ArkTS.
#[napi]
pub fn engine_version() -> String {
    ENGINE_VERSION.to_string()
}

/// Smoke-test NAPI export: feeds text into the Rust VT engine and returns cursor info.
#[napi]
pub fn vt_smoke_test(input: String) -> String {
    let mut engine = SessionEngine::new(80, 24);
    engine.feed_output(input.as_bytes());
    let snap = engine.take_snapshot();
    format!(
        "grid={}x{},cursor=({},{}),cells={}",
        snap.size.cols,
        snap.size.rows,
        snap.cursor_col,
        snap.cursor_row,
        snap.cells.len()
    )
}
