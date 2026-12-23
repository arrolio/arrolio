//! Native extension entry point for the arrolio gem.
//!
//! `#[magnus::init]` has to live in this cdylib crate: the `arrolio` rlib
//! is `#![forbid(unsafe_code)]`, so its `arrolio::ffi::ruby::init` only
//! defines the `Arrolio::Native` module functions and returns the magnus
//! error unchanged.

use magnus::{Error, Ruby};

extern "C" {
    // Ruby shuts extension methods out of non-main Ractors by default;
    // this flips that for every method defined by the remainder of Init.
    fn rb_ext_ractor_safe(flag: bool);
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: rb_ext_ractor_safe only sets the defining-extension flag for
    // the rest of this Init. Every Arrolio::Native function is stateless
    // (input in, JSON/bytes out), runs under the GVL, and keeps no Ruby
    // object across calls, so it is callable from any Ractor.
    unsafe { rb_ext_ractor_safe(true) };
    arrolio::ffi::ruby::init(ruby)
}
