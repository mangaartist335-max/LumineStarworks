//! The in-app updater only installs files signed with the BuildBrief updater
//! key. This checks the public key built into the app against a fixture signed
//! with the real private key (which is never in the repository), using the same
//! verification library and steps as tauri-plugin-updater.

use base64::Engine;
use minisign_verify::{PublicKey, Signature};

const PUBLIC_KEY: &str = include_str!("../updater-public.key");
const SAMPLE: &[u8] = include_bytes!("fixtures/update-sample.bin");
const SAMPLE_SIG: &str = include_str!("fixtures/update-sample.bin.sig");

fn decode(b64: &str) -> String {
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(b64.trim())
        .expect("valid base64");
    String::from_utf8(bytes).expect("utf-8")
}

fn key() -> PublicKey {
    PublicKey::decode(&decode(PUBLIC_KEY)).expect("the app's public key is valid")
}

fn signature() -> Signature {
    Signature::decode(&decode(SAMPLE_SIG)).expect("the fixture signature is valid")
}

#[test]
fn a_correctly_signed_file_is_accepted() {
    key().verify(SAMPLE, &signature(), true).expect("signature verifies");
}

#[test]
fn a_changed_file_is_rejected() {
    let mut tampered = SAMPLE.to_vec();
    tampered[0] ^= 0x01;
    assert!(key().verify(&tampered, &signature(), true).is_err());
}

#[test]
fn the_signature_records_the_version_it_was_signed_for() {
    // tauri-plugin-updater (requireSignedVersion) compares this with the
    // version the update feed announces, which blocks downgrade tricks.
    assert!(signature().trusted_comment().contains("version:9.9.9"));
}

#[test]
fn a_signature_from_another_key_is_rejected() {
    // A different, freshly generated minisign public key.
    let other = "RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3";
    let other = PublicKey::from_base64(other).expect("valid key");
    assert!(other.verify(SAMPLE, &signature(), true).is_err());
}
