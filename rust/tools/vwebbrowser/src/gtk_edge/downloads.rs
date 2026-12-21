//! Downloads on the GTK side (`src/downloads.vlt` decides).
//!
//! - The shared session's `download-started` gives every download a fresh
//!   edge-local key; its signals become `UiEvent`s under that key.
//!   `decide-destination` is answered later (WebKit waits): the program sends
//!   `SetDownloadDestination`, or `AskDownloadDestination` (a save dialog;
//!   dismissing it cancels the download).
//! - Progress is reported at each whole percent (each MiB while the size is
//!   unknown), not on every chunk.
//! - A main-frame response that is an attachment, or that WebKit cannot
//!   show, is downloaded instead (`response`, from `decide-policy`); so is
//!   a PDF when `pdf_inline` is off (WebKitGTK shows PDFs in its built-in
//!   PDF.js viewer otherwise).
//! - Open and Show in folder go through `gtk::FileLauncher` (the desktop
//!   portal when there is one); a failure is reported as `LaunchFailed`.

use std::cell::{Cell, RefCell};
use std::collections::HashMap;
use std::rc::Rc;

use gtk::{gio, glib};
use gtk4 as gtk;
use webkit6::prelude::*;
use webkit6::{Download, DownloadError, NetworkSession, PolicyDecision, ResponsePolicyDecision};

use super::Shared;
use crate::ui::UiEvent;

/// One download in progress.
struct Running {
    download: Download,
    failed: Cell<bool>,
    /// The last progress mark reported (see [`step`]).
    mark: Cell<u64>,
}

/// The downloads in progress, by key.
#[derive(Default)]
pub(super) struct Downloads {
    running: RefCell<HashMap<u64, Rc<Running>>>,
}

impl Downloads {
    fn get(&self, key: u64) -> Option<Rc<Running>> {
        self.running.borrow().get(&key).cloned()
    }

    fn download(&self, key: u64) -> Option<Download> {
        self.get(key).map(|r| r.download.clone())
    }
}

/// The progress mark `received` bytes reach: whole percent of a known
/// `total`, else whole MiB. Reported only when it moves past `mark`.
pub(super) fn step(mark: u64, received: u64, total: u64) -> Option<u64> {
    let now = received
        .saturating_mul(100)
        .checked_div(total)
        .unwrap_or(received >> 20);
    (now > mark).then_some(now)
}

/// Whether a `Content-Disposition` value asks for a download.
pub(super) fn is_attachment(disposition: Option<&str>) -> bool {
    disposition.is_some_and(|d| {
        d.trim_start()
            .get(..10)
            .is_some_and(|head| head.eq_ignore_ascii_case("attachment"))
    })
}

/// A destination WebKit reports, as a path (WebKitGTK 6 gives a path; a
/// `file://` URI is accepted too).
fn path_of(destination: &str) -> String {
    if destination.starts_with("file://") {
        glib::filename_from_uri(destination)
            .map(|(path, _)| path.to_string_lossy().into_owned())
            .unwrap_or_else(|_| destination.to_string())
    } else {
        destination.to_string()
    }
}

/// Every download of `session` is reported (once, when the session is made);
/// `private` for the private session (its downloads are never stored).
pub(super) fn wire_session(session: &NetworkSession, shared: &Rc<Shared>, private: bool) {
    let s = Rc::clone(shared);
    session.connect_download_started(move |_, download| started(&s, download, private));
}

fn started(shared: &Rc<Shared>, download: &Download, private: bool) {
    let key = shared.next_nonce();
    let uri = download
        .request()
        .and_then(|r| r.uri())
        .map(|u| u.to_string())
        .unwrap_or_default();
    shared.downloads.running.borrow_mut().insert(
        key,
        Rc::new(Running {
            download: download.clone(),
            failed: Cell::new(false),
            mark: Cell::new(0),
        }),
    );
    shared
        .outbox
        .emit(UiEvent::DownloadStarted { key, uri, private });

    let s = Rc::clone(shared);
    download.connect_decide_destination(move |_, suggested| {
        let suggested = suggested.to_string();
        s.outbox
            .emit(UiEvent::DownloadDestination { key, suggested });
        // WebKit waits for set_destination (or a cancel).
        true
    });

    let s = Rc::clone(shared);
    download.connect_created_destination(move |_, destination| {
        let path = path_of(destination);
        s.outbox.emit(UiEvent::DownloadCreated { key, path });
    });

    let s = Rc::clone(shared);
    download.connect_received_data(move |download, _| {
        let Some(running) = s.downloads.get(key) else {
            return;
        };
        let received = download.received_data_length();
        let total = download.response().map_or(0, |r| r.content_length());
        if let Some(mark) = step(running.mark.get(), received, total) {
            running.mark.set(mark);
            s.outbox.emit(UiEvent::DownloadProgress {
                key,
                received,
                total,
            });
        }
    });

    let s = Rc::clone(shared);
    download.connect_failed(move |_, error| {
        let cancelled = error.matches(DownloadError::CancelledByUser);
        let why = error.message().to_string();
        failed(&s, key, why, cancelled);
    });

    // `finished` follows `failed` too: only a download that did not fail
    // finished.
    let s = Rc::clone(shared);
    download.connect_finished(move |download| {
        let running = s.downloads.running.borrow_mut().remove(&key);
        if running.is_some_and(|r| !r.failed.get()) {
            let received = download.received_data_length();
            s.outbox.emit(UiEvent::DownloadFinished { key, received });
        }
    });
}

/// Whether a MIME type is a PDF.
pub(super) fn is_pdf(mime: &str) -> bool {
    let essence = mime.split(';').next().unwrap_or_default().trim();
    essence.eq_ignore_ascii_case("application/pdf")
        || essence.eq_ignore_ascii_case("application/x-pdf")
}

/// `decide-policy` for a response: an attachment, a type WebKit cannot
/// show, or (with `pdf_inline` off) a PDF, in the main frame is downloaded.
/// True when the edge decided.
pub(super) fn response(shared: &Shared, decision: &PolicyDecision) -> bool {
    let Some(r) = decision.downcast_ref::<ResponsePolicyDecision>() else {
        return false;
    };
    if !r.is_main_frame_main_resource() {
        return false;
    }
    let disposition = r
        .response()
        .and_then(|resp| resp.http_headers())
        .and_then(|h| h.one("Content-Disposition"))
        .map(|v| v.to_string());
    let pdf_out = shared
        .config
        .borrow()
        .as_ref()
        .is_some_and(|c| !c.pdf_inline)
        && r.response()
            .and_then(|resp| resp.mime_type())
            .is_some_and(|m| is_pdf(&m));
    if is_attachment(disposition.as_deref()) || !r.is_mime_type_supported() || pdf_out {
        decision.download();
        true
    } else {
        false
    }
}

/// `SetDownloadDestination`.
pub(super) fn set_destination(shared: &Shared, key: u64, path: &str) {
    if let Some(download) = shared.downloads.download(key) {
        download.set_destination(path);
    }
}

/// `AskDownloadDestination`: a save dialog over `window`, in `folder`.
/// Dismissed, the download is cancelled and reported so at once (WebKit
/// may not report a download cancelled before it had a destination).
pub(super) fn ask_destination(
    shared: &Rc<Shared>,
    window: &gtk::ApplicationWindow,
    key: u64,
    folder: &str,
    name: &str,
) {
    let Some(download) = shared.downloads.download(key) else {
        return;
    };
    let _ = std::fs::create_dir_all(folder);
    let dialog = gtk::FileDialog::new();
    dialog.set_title("Save download");
    dialog.set_modal(true);
    dialog.set_initial_folder(Some(&gio::File::for_path(folder)));
    dialog.set_initial_name(Some(name));
    let s = Rc::clone(shared);
    dialog.save(Some(window), None::<&gio::Cancellable>, move |chosen| {
        match chosen.ok().and_then(|file| file.path()) {
            Some(path) => {
                // The dialog asked before replacing a file.
                download.set_allow_overwrite(true);
                download.set_destination(&path.to_string_lossy());
            }
            None => {
                failed(&s, key, "no destination chosen".to_string(), true);
                download.cancel();
            }
        }
    });
}

/// A download that failed (or was cancelled), reported once: WebKit's
/// `failed` after the edge already reported a cancel is not news.
fn failed(shared: &Shared, key: u64, why: String, cancelled: bool) {
    let Some(running) = shared.downloads.get(key) else {
        return;
    };
    if running.failed.replace(true) {
        return;
    }
    shared.outbox.emit(UiEvent::DownloadFailed {
        key,
        why,
        cancelled,
    });
}

/// `CancelDownload`: cancelled, and reported so at once.
pub(super) fn cancel(shared: &Shared, key: u64) {
    if let Some(download) = shared.downloads.download(key) {
        failed(shared, key, "cancelled".to_string(), true);
        download.cancel();
    }
}

/// `OpenFile` (`folder` false) and `ShowInFolder` (true).
pub(super) fn launch(
    shared: &Rc<Shared>,
    window: &gtk::ApplicationWindow,
    path: &str,
    folder: bool,
) {
    let launcher = gtk::FileLauncher::new(Some(&gio::File::for_path(path)));
    let (s, shown) = (Rc::clone(shared), path.to_string());
    let done = move |outcome: Result<(), glib::Error>| {
        if let Err(e) = outcome {
            s.outbox
                .emit(UiEvent::LaunchFailed(format!("{shown}: {}", e.message())));
        }
    };
    if folder {
        launcher.open_containing_folder(Some(window), None::<&gio::Cancellable>, done);
    } else {
        launcher.launch(Some(window), None::<&gio::Cancellable>, done);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn progress_is_reported_per_percent_or_per_mib() {
        assert_eq!(step(0, 0, 1000), None);
        assert_eq!(step(0, 10, 1000), Some(1));
        assert_eq!(step(1, 15, 1000), None);
        assert_eq!(step(1, 1000, 1000), Some(100));
        assert_eq!(step(0, (1 << 20) - 1, 0), None);
        assert_eq!(step(0, 3 << 20, 0), Some(3));
    }

    #[test]
    fn attachments_are_recognised_case_insensitively() {
        assert!(is_attachment(Some("attachment; filename=\"file.bin\"")));
        assert!(is_attachment(Some("  Attachment")));
        assert!(!is_attachment(Some("inline")));
        assert!(!is_attachment(Some("attach")));
        assert!(!is_attachment(None));
    }

    #[test]
    fn pdfs_are_recognised_by_their_mime_essence() {
        assert!(is_pdf("application/pdf"));
        assert!(is_pdf("Application/PDF; charset=binary"));
        assert!(is_pdf("application/x-pdf"));
        assert!(!is_pdf("text/html"));
        assert!(!is_pdf("application/pdfx"));
    }

    #[test]
    fn destinations_are_paths() {
        assert_eq!(
            path_of("/home/u/Downloads/a.bin"),
            "/home/u/Downloads/a.bin"
        );
        assert_eq!(
            path_of("file:///home/u/Downloads/a%20b.bin"),
            "/home/u/Downloads/a b.bin"
        );
    }
}
