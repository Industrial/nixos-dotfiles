//! `vwebbrowser-filtergen OUT_DIR NAME=LIST...`: EasyList-style filter lists
//! to WebKit content-blocker JSON, one `NAME.json` per list (numbered when a
//! list is over WebKit's rule cap). Run at build time by default.nix; the
//! program is `blocker::generate`.

use std::process::ExitCode;

use id_effect::HNil;
use id_effect_cli::RunMainConfig;
use vwebbrowser::blocker;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let program = blocker::generate(args).map(|lines| {
        for line in lines {
            println!("{line}");
        }
    });
    id_effect_cli::run_main(program, HNil, RunMainConfig::default())
}
