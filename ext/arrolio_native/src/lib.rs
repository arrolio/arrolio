//! Native extension entry point for the arrolio gem.
//!
//! `#[magnus::init]` has to live in this cdylib crate: the `arrolio` rlib
//! is `#![forbid(unsafe_code)]`, so its `arrolio::ffi::ruby::init` only
//! defines the `Arrolio::Native` module functions and returns the magnus
//! error unchanged.

use magnus::{Error, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    arrolio::ffi::ruby::init(ruby)
}
