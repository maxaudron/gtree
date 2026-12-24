use clap::CommandFactory;
use clap_complete::{Shell, generate_to};

include!("src/config/args.rs");

fn main() {
    let outdir = match std::env::var_os("OUT_DIR") {
        None => return,
        Some(outdir) => outdir,
    };

    let mut cmd = Args::command();

    for shell in [
        Shell::Bash,
        Shell::Zsh,
        Shell::Fish,
        Shell::PowerShell,
        Shell::Elvish,
    ] {
        let _path = generate_to(shell, &mut cmd, "gtree", &outdir).unwrap();
        // println!("cargo:warning=completion file is generated: {path:?}");
    }
}
