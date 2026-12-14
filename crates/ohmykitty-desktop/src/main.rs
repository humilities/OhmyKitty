use ohmykitty_engine::{ENGINE_VERSION, SessionEngine};

fn main() {
    let mut engine = SessionEngine::new(80, 24);
    engine.feed_output(b"Hello from OhmyKitty engine!\r\n");
    let snap = engine.take_snapshot();
    println!(
        "OhmyKitty Desktop Harness v{} | grid={}x{} | cursor=({}, {}) | cells={}",
        ENGINE_VERSION,
        snap.size.cols,
        snap.size.rows,
        snap.cursor_col,
        snap.cursor_row,
        snap.cells.len()
    );
}
