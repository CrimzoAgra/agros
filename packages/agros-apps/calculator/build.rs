//! Builds the Calculator's bridge to libqalculate (src/qalc.cpp) and links the library.

fn main() {
    let lib = pkg_config::probe_library("libqalculate").expect("libqalculate (pacman -S libqalculate)");
    cc::Build::new().cpp(true).std("c++17").file("src/qalc.cpp").includes(&lib.include_paths).compile("agros_qalc");
    println!("cargo:rerun-if-changed=src/qalc.cpp");
}
