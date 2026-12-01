//! The sidebar: the tab tree as a `ListView` over a `TreeListModel`, one
//! `TreeExpander` row per tab.
//!
//! Each `RenderTree` either patches the rows in place (same tabs, same
//! shape: a title, a spinner, a favicon changed) or rebuilds the model,
//! keeping which parents the user collapsed. Snapshots are tens of rows.

use std::cell::{Cell, RefCell};
use std::collections::{HashMap, HashSet};
use std::rc::Rc;

use gtk::prelude::*;
use gtk::{gdk, gio, glib, pango};
use gtk4 as gtk;

use super::Shared;
use crate::ui::{Container, DropPlace, TabId, TabRow, TreeSnapshot, UiEvent};

const GENERIC_ICON: &str = "text-html-symbolic";

/// Where a drop at `y` lands on a row `height` tall: its upper third is in
/// front of the row, the middle onto it, the lower third after it.
pub(super) fn place_at(y: f64, height: f64) -> DropPlace {
    if height <= 0.0 {
        return DropPlace::Into;
    }
    let at = y / height;
    if at < 1.0 / 3.0 {
        DropPlace::Before
    } else if at < 2.0 / 3.0 {
        DropPlace::Into
    } else {
        DropPlace::After
    }
}

/// The event for the tab `dragged` dropped at `y` on the row of `target`
/// (`height` tall), or below the rows (None: the end of the top-level tabs).
/// None for a tab dropped on its own row.
pub(super) fn drop_event(
    dragged: u64,
    target: Option<TabId>,
    y: f64,
    height: f64,
) -> Option<UiEvent> {
    let tab = TabId { id: dragged };
    match target {
        Some(row) if row == tab => None,
        Some(row) => Some(UiEvent::MoveRequested {
            tab,
            target: Some(row),
            place: place_at(y, height),
        }),
        None => Some(UiEvent::MoveRequested {
            tab,
            target: None,
            place: DropPlace::After,
        }),
    }
}

/// What `presses` clicks of the primary button in the sidebar ask of the
/// program: a double click on empty space (`on_item` false: below the rows,
/// not on a row or the scrollbar) opens a new tab, as Ctrl+T does (#626).
/// Anything else is the rows' own business (select, drag).
pub(super) fn click_event(presses: i32, on_item: bool) -> Option<UiEvent> {
    (presses == 2 && !on_item).then_some(UiEvent::NewTabRequested)
}

/// What a middle-click on the row showing `id` asks: its tab closed, as the
/// row's close button does (#632).
pub(super) fn middle_clicked(id: Option<TabId>) -> Option<UiEvent> {
    id.map(UiEvent::CloseRequested)
}

/// Whether the point (`x`, `y`) of `area` is on a row or a scrollbar: the
/// picked widget or one of its ancestors up to `area` is one.
fn on_item(area: &gtk::Widget, x: f64, y: f64) -> bool {
    let mut at = area.pick(x, y, gtk::PickFlags::DEFAULT);
    while let Some(w) = at {
        if w == *area {
            return false;
        }
        if matches!(w.css_name().as_str(), "row" | "scrollbar") {
            return true;
        }
        at = w.parent();
    }
    false
}

/// A double click on the sidebar's empty space opens a new tab (#626). In
/// the capture phase and never claiming, so the rows' own clicks and drags
/// go on as before.
fn empty_double_click(shared: &Rc<Shared>) -> gtk::GestureClick {
    let click = gtk::GestureClick::builder()
        .button(gdk::BUTTON_PRIMARY)
        .propagation_phase(gtk::PropagationPhase::Capture)
        .build();
    let s = Rc::clone(shared);
    click.connect_pressed(move |click, presses, x, y| {
        let on = click.widget().is_some_and(|area| on_item(&area, x, y));
        if let Some(e) = click_event(presses, on) {
            s.outbox.emit(e);
        }
    });
    click
}

/// A drop target for a dragged tab (its id, a `u64`) that emits what
/// `event` makes of the drop.
fn tab_drop(
    shared: &Rc<Shared>,
    event: impl Fn(&gtk::DropTarget, u64, f64) -> Option<UiEvent> + 'static,
) -> gtk::DropTarget {
    let drop = gtk::DropTarget::new(glib::Type::U64, gdk::DragAction::MOVE);
    let s = Rc::clone(shared);
    drop.connect_drop(move |drop, value, _, y| {
        match value.get::<u64>().ok().and_then(|id| event(drop, id, y)) {
            Some(e) => {
                s.outbox.emit(e);
                true
            }
            None => false,
        }
    });
    drop
}

/// The parent of each row, from the depth-first depths: the nearest
/// earlier row one level up. A depth that skips levels hangs off the
/// deepest open ancestor.
pub(super) fn parents(depths: &[usize]) -> Vec<Option<usize>> {
    let mut path: Vec<usize> = Vec::new();
    depths
        .iter()
        .enumerate()
        .map(|(i, &depth)| {
            path.truncate(depth);
            let parent = path.last().copied();
            path.push(i);
            parent
        })
        .collect()
}

/// The same tabs in the same places: the model can be patched in place.
pub(super) fn same_shape(old: &[TabRow], new: &[TabRow]) -> bool {
    old.len() == new.len()
        && old
            .iter()
            .zip(new)
            .all(|(a, b)| a.id == b.id && a.depth == b.depth && a.has_children == b.has_children)
}

/// A row's text: the title, else the address, else a placeholder.
pub(super) fn label_of(row: &TabRow) -> &str {
    if !row.title.is_empty() {
        &row.title
    } else if !row.uri.is_empty() {
        &row.uri
    } else {
        "New tab"
    }
}

/// The row's speaker: its icon and tooltip, or None (hidden) for a silent,
/// unmuted tab. Muted wins: a muted tab shows the muted speaker, playing or
/// not, so it can be unmuted (#631).
pub(super) fn speaker(row: &TabRow) -> Option<(&'static str, &'static str)> {
    if row.muted {
        Some(("audio-volume-muted-symbolic", "Unmute tab (Ctrl+M)"))
    } else if row.audio {
        Some(("audio-volume-high-symbolic", "Mute tab (Ctrl+M)"))
    } else {
        None
    }
}

/// What a click on a row's speaker asks: the tab muted or unmuted.
pub(super) fn speaker_clicked(tab: Option<TabId>) -> Option<UiEvent> {
    tab.map(UiEvent::MuteToggled)
}

/// The row menu's pin item: what it does to the row's tab (#634).
pub(super) fn pin_label(pinned: bool) -> &'static str {
    if pinned { "Unpin tab" } else { "Pin tab" }
}

/// What the row menu's pin item asks: the tab pinned or unpinned.
pub(super) fn pin_clicked(tab: Option<TabId>) -> Option<UiEvent> {
    tab.map(UiEvent::PinToggled)
}

/// The rows' right-click menu (#634): one for the sidebar, pointed at the
/// clicked row, its item saying what it does to that row's tab.
pub(super) struct RowMenu {
    popover: gtk::PopoverMenu,
    actions: gio::SimpleActionGroup,
    target: Cell<Option<TabId>>,
}

impl RowMenu {
    fn new(shared: &Rc<Shared>) -> Rc<Self> {
        let popover = gtk::PopoverMenu::from_model(None::<&gio::MenuModel>);
        popover.set_has_arrow(false);
        popover.set_halign(gtk::Align::Start);
        let menu = Rc::new(RowMenu {
            popover,
            actions: gio::SimpleActionGroup::new(),
            target: Cell::new(None),
        });
        let pin = gio::SimpleAction::new("pin", None);
        let (m, s) = (Rc::downgrade(&menu), Rc::clone(shared));
        pin.connect_activate(move |_, _| {
            if let Some(e) = m.upgrade().and_then(|m| pin_clicked(m.target.get())) {
                s.outbox.emit(e);
            }
        });
        menu.actions.add_action(&pin);
        menu
    }

    /// The menu lives on `parent` (the sidebar), its actions as `row.*`.
    fn attach(&self, parent: &gtk::ScrolledWindow) {
        self.popover.set_parent(parent);
        parent.insert_action_group("row", Some(&self.actions));
    }

    /// The menu for `tab`, at (`x`, `y`) in `from` (its row).
    fn open(&self, from: &gtk::Widget, x: f64, y: f64, tab: TabId, pinned: bool) {
        let Some(parent) = self.popover.parent() else {
            return;
        };
        let Some(at) = from.compute_point(&parent, &gtk::graphene::Point::new(x as f32, y as f32))
        else {
            return;
        };
        self.target.set(Some(tab));
        let model = gio::Menu::new();
        model.append(Some(pin_label(pinned)), Some("row.pin"));
        self.popover.set_menu_model(Some(&model));
        self.popover.set_pointing_to(Some(&gdk::Rectangle::new(
            at.x() as i32,
            at.y() as i32,
            1,
            1,
        )));
        self.popover.popup();
    }
}

/// One tab in the model: its row, and its children's store if it has any.
struct RowCell {
    row: RefCell<TabRow>,
    children: Option<gio::ListStore>,
}

fn cell_of(object: &glib::Object) -> Option<Rc<RowCell>> {
    let boxed = object.downcast_ref::<glib::BoxedAnyObject>()?;
    let cell = boxed.try_borrow::<Rc<RowCell>>().ok()?;
    Some(Rc::clone(&cell))
}

fn cell_of_row(row: &gtk::TreeListRow) -> Option<Rc<RowCell>> {
    row.item().and_then(|object| cell_of(&object))
}

/// The widgets of one list item.
#[derive(Clone)]
pub(super) struct RowWidgets {
    expander: gtk::TreeExpander,
    /// The container's colour stripe (hidden for Default) and its colour.
    stripe: gtk::DrawingArea,
    colour: Rc<Cell<Option<gdk::RGBA>>>,
    icon: gtk::Image,
    title: gtk::Label,
    spinner: gtk::Spinner,
    crashed: gtk::Image,
    /// The speaker (playing or muted; a click mutes or unmutes).
    sound: gtk::Button,
    /// The pin a pinned tab shows; a pinned tab has no close button.
    pin: gtk::Image,
    close: gtk::Button,
    /// Whether the tab is pinned (the row menu says Pin or Unpin).
    pinned: Rc<Cell<bool>>,
    /// The tab the item shows (the close and speaker buttons' target).
    id: Rc<Cell<Option<TabId>>>,
    /// The bound row and its `notify::expanded` handler (the user folding
    /// or unfolding the branch).
    expanded: Rc<RefCell<Option<(gtk::TreeListRow, glib::SignalHandlerId)>>>,
}

impl RowWidgets {
    fn new(shared: &Rc<Shared>, menu: &Rc<RowMenu>) -> Self {
        let pin = gtk::Image::from_icon_name("view-pin-symbolic");
        pin.set_tooltip_text(Some("Pinned tab"));
        pin.set_visible(false);
        let pinned: Rc<Cell<bool>> = Rc::default();
        let icon = gtk::Image::from_icon_name(GENERIC_ICON);
        icon.set_pixel_size(16);
        let title = gtk::Label::builder()
            .xalign(0.0)
            .hexpand(true)
            .ellipsize(pango::EllipsizeMode::End)
            .build();
        let spinner = gtk::Spinner::new();
        let crashed = gtk::Image::from_icon_name("dialog-warning-symbolic");
        crashed.set_tooltip_text(Some("The page crashed: reload it"));
        let sound = gtk::Button::from_icon_name("audio-volume-high-symbolic");
        sound.add_css_class("flat");
        sound.set_visible(false);
        let close = gtk::Button::from_icon_name("window-close-symbolic");
        close.add_css_class("flat");
        close.set_tooltip_text(Some("Close tab"));
        let colour: Rc<Cell<Option<gdk::RGBA>>> = Rc::new(Cell::new(None));
        let stripe = gtk::DrawingArea::builder()
            .content_width(4)
            .vexpand(true)
            .visible(false)
            .build();
        let painted = Rc::clone(&colour);
        stripe.set_draw_func(move |_, cr, width, height| {
            if let Some(c) = painted.get() {
                cr.set_source_rgba(
                    f64::from(c.red()),
                    f64::from(c.green()),
                    f64::from(c.blue()),
                    f64::from(c.alpha()),
                );
                cr.rectangle(0.0, 0.0, f64::from(width), f64::from(height));
                let _ = cr.fill();
            }
        });
        let line = gtk::Box::new(gtk::Orientation::Horizontal, 6);
        line.append(&stripe);
        line.append(&pin);
        line.append(&icon);
        line.append(&title);
        line.append(&spinner);
        line.append(&crashed);
        line.append(&sound);
        line.append(&close);
        let expander = gtk::TreeExpander::new();
        expander.set_child(Some(&line));
        let id: Rc<Cell<Option<TabId>>> = Rc::new(Cell::new(None));
        // Drag a row onto another to re-parent it, between two to reorder.
        let drag = gtk::DragSource::new();
        drag.set_actions(gdk::DragAction::MOVE);
        let dragged = Rc::clone(&id);
        drag.connect_prepare(move |_, _, _| {
            dragged
                .get()
                .map(|tab| gdk::ContentProvider::for_value(&tab.id.to_value()))
        });
        expander.add_controller(drag);
        let row = Rc::clone(&id);
        expander.add_controller(tab_drop(shared, move |drop, dragged, y| {
            let height = drop.widget().map_or(0, |w| w.height());
            drop_event(dragged, Some(row.get()?), y, f64::from(height))
        }));
        let (target, s) = (Rc::clone(&id), Rc::clone(shared));
        close.connect_clicked(move |_| {
            if let Some(id) = target.get() {
                s.outbox.emit(UiEvent::CloseRequested(id));
            }
        });
        let (target, s) = (Rc::clone(&id), Rc::clone(shared));
        sound.connect_clicked(move |_| {
            if let Some(event) = speaker_clicked(target.get()) {
                s.outbox.emit(event);
            }
        });
        // A middle-click on the row closes its tab too (#632). Claimed, so
        // the row neither selects nor drags (both are the primary button's).
        let middle = gtk::GestureClick::builder()
            .button(gdk::BUTTON_MIDDLE)
            .build();
        middle.connect_pressed(|click, _, _, _| {
            click.set_state(gtk::EventSequenceState::Claimed);
        });
        let (target, s) = (Rc::clone(&id), Rc::clone(shared));
        middle.connect_released(move |_, _, _, _| {
            if let Some(e) = middle_clicked(target.get()) {
                s.outbox.emit(e);
            }
        });
        expander.add_controller(middle);
        // A right-click opens the row menu (Pin tab / Unpin tab, #634).
        let right = gtk::GestureClick::builder()
            .button(gdk::BUTTON_SECONDARY)
            .build();
        let (target, flag, m) = (Rc::clone(&id), Rc::clone(&pinned), Rc::clone(menu));
        right.connect_pressed(move |click, _, x, y| {
            click.set_state(gtk::EventSequenceState::Claimed);
            if let (Some(tab), Some(row)) = (target.get(), click.widget()) {
                m.open(&row, x, y, tab, flag.get());
            }
        });
        expander.add_controller(right);
        RowWidgets {
            expander,
            stripe,
            colour,
            icon,
            title,
            spinner,
            crashed,
            sound,
            pin,
            close,
            pinned,
            id,
            expanded: Rc::default(),
        }
    }
}

/// What the item factory and the favicon handler share: the bound items by
/// tab, each list item's widgets, and the favicons.
#[derive(Default)]
pub(super) struct Rows {
    bound: RefCell<HashMap<TabId, RowWidgets>>,
    by_item: RefCell<HashMap<gtk::ListItem, RowWidgets>>,
    favicons: RefCell<HashMap<TabId, gdk::Texture>>,
    /// Each configured container's colour and name, by key (SetContainers).
    colours: RefCell<HashMap<String, (gdk::RGBA, String)>>,
}

impl Rows {
    /// The containers' colours from now on, and every row shown again.
    pub(super) fn set_colours(&self, containers: &[Container], rows: &[TabRow]) {
        *self.colours.borrow_mut() = containers
            .iter()
            .filter_map(|c| {
                let rgba = gdk::RGBA::parse(c.colour.as_str()).ok()?;
                Some((c.key.clone(), (rgba, c.name.clone())))
            })
            .collect();
        for row in rows {
            self.refresh(row);
        }
    }

    fn show_container(&self, w: &RowWidgets, row: &TabRow) {
        let found = self.colours.borrow().get(&row.container).cloned();
        w.colour.set(found.as_ref().map(|f| f.0));
        w.stripe.set_visible(found.is_some());
        w.stripe
            .set_tooltip_text(found.as_ref().map(|f| f.1.as_str()));
        w.stripe.queue_draw();
    }

    fn show(&self, w: &RowWidgets, row: &TabRow) {
        w.title.set_text(label_of(row));
        w.title.set_tooltip_text(Some(&row.uri));
        w.spinner.set_visible(row.loading);
        w.spinner.set_spinning(row.loading);
        w.crashed.set_visible(row.crashed);
        let shown = speaker(row);
        w.sound.set_visible(shown.is_some());
        if let Some((icon, tip)) = shown {
            w.sound.set_icon_name(icon);
            w.sound.set_tooltip_text(Some(tip));
        }
        // A pinned tab shows its pin and no close button (Ctrl+W and a
        // middle-click still close it).
        w.pinned.set(row.pinned);
        w.pin.set_visible(row.pinned);
        w.close.set_visible(!row.pinned);
        // An unloaded tab (nothing loaded until it is selected) is dimmed.
        for part in [w.icon.upcast_ref::<gtk::Widget>(), w.title.upcast_ref()] {
            if row.unloaded {
                part.add_css_class("dim-label");
            } else {
                part.remove_css_class("dim-label");
            }
        }
        w.expander.set_hide_expander(!row.has_children);
        self.show_container(w, row);
        self.show_icon(w, row.id);
    }

    fn show_icon(&self, w: &RowWidgets, id: TabId) {
        let favicon = self.favicons.borrow().get(&id).cloned();
        match favicon {
            Some(texture) => w.icon.set_paintable(Some(&texture)),
            None => w.icon.set_icon_name(Some(GENERIC_ICON)),
        }
    }

    fn bound_widgets(&self, id: TabId) -> Option<RowWidgets> {
        self.bound.borrow().get(&id).cloned()
    }

    fn refresh(&self, row: &TabRow) {
        if let Some(w) = self.bound_widgets(row.id) {
            self.show(&w, row);
        }
    }

    pub(super) fn set_favicon(&self, id: TabId, favicon: Option<gdk::Texture>) {
        match favicon {
            Some(texture) => self.favicons.borrow_mut().insert(id, texture),
            None => self.favicons.borrow_mut().remove(&id),
        };
        if let Some(w) = self.bound_widgets(id) {
            self.show_icon(&w, id);
        }
    }

    pub(super) fn forget(&self, id: TabId) {
        self.favicons.borrow_mut().remove(&id);
    }
}

/// The sidebar's model state (owned by the registry, touched by commands).
#[derive(Default)]
pub(super) struct Tree {
    rows: Vec<TabRow>,
    items: HashMap<TabId, glib::BoxedAnyObject>,
}

impl Tree {
    pub(super) fn row(&self, id: TabId) -> Option<&TabRow> {
        self.rows.iter().find(|row| row.id == id)
    }

    pub(super) fn rows(&self) -> &[TabRow] {
        &self.rows
    }
}

/// The sidebar widget (the tree, scrolled) and its selection model. Tab
/// search is Ctrl+Shift+A (the palette over the tabs), not a field here
/// (#627).
pub(super) fn build(shared: &Rc<Shared>) -> (gtk::ScrolledWindow, gtk::SingleSelection) {
    let selection = gtk::SingleSelection::builder()
        .autoselect(false)
        .can_unselect(true)
        .build();
    let s = Rc::clone(shared);
    selection.connect_selected_notify(move |selection| {
        // The edge's own model and selection changes are not the user's.
        if s.syncing.get() {
            return;
        }
        let picked = selection
            .selected_item()
            .and_downcast::<gtk::TreeListRow>()
            .and_then(|row| cell_of_row(&row))
            .map(|cell| cell.row.borrow().id);
        if let Some(id) = picked
            && Some(id) != s.selected.get()
        {
            s.outbox.emit(UiEvent::SelectRequested(id));
        }
    });

    let menu = RowMenu::new(shared);
    let factory = gtk::SignalListItemFactory::new();
    let (s, m) = (Rc::clone(shared), Rc::clone(&menu));
    factory.connect_setup(move |_, object| {
        if let Some(item) = object.downcast_ref::<gtk::ListItem>() {
            let w = RowWidgets::new(&s, &m);
            item.set_child(Some(&w.expander));
            s.rows.by_item.borrow_mut().insert(item.clone(), w);
        }
    });
    let s = Rc::clone(shared);
    factory.connect_bind(move |_, object| {
        let Some(item) = object.downcast_ref::<gtk::ListItem>() else {
            return;
        };
        let Some(w) = s.rows.by_item.borrow().get(item).cloned() else {
            return;
        };
        let Some(list_row) = item.item().and_downcast::<gtk::TreeListRow>() else {
            return;
        };
        w.expander.set_list_row(Some(&list_row));
        let s2 = Rc::clone(&s);
        let handler = list_row.connect_expanded_notify(move |row| {
            // The edge's own expansion (a render) is not the user's.
            if s2.syncing.get() || !row.is_expandable() {
                return;
            }
            if let Some(cell) = cell_of_row(row) {
                let id = cell.row.borrow().id;
                s2.outbox
                    .emit(UiEvent::CollapseToggled(id, !row.is_expanded()));
            }
        });
        if let Some((old, h)) = w.expanded.replace(Some((list_row.clone(), handler))) {
            old.disconnect(h);
        }
        if let Some(cell) = cell_of_row(&list_row) {
            let row = cell.row.borrow().clone();
            w.id.set(Some(row.id));
            s.rows.bound.borrow_mut().insert(row.id, w.clone());
            s.rows.show(&w, &row);
        }
    });
    let s = Rc::clone(shared);
    factory.connect_unbind(move |_, object| {
        let Some(item) = object.downcast_ref::<gtk::ListItem>() else {
            return;
        };
        let Some(w) = s.rows.by_item.borrow().get(item).cloned() else {
            return;
        };
        if let Some(id) = w.id.take() {
            let mut bound = s.rows.bound.borrow_mut();
            if bound.get(&id).is_some_and(|b| b.expander == w.expander) {
                bound.remove(&id);
            }
        }
        if let Some((row, h)) = w.expanded.take() {
            row.disconnect(h);
        }
        w.expander.set_list_row(None);
    });
    let s = Rc::clone(shared);
    factory.connect_teardown(move |_, object| {
        if let Some(item) = object.downcast_ref::<gtk::ListItem>() {
            s.rows.by_item.borrow_mut().remove(item);
        }
    });

    let list = gtk::ListView::new(Some(selection.clone()), Some(factory));
    list.add_css_class("navigation-sidebar");
    // Below the rows (a row's own target takes a drop on it first).
    list.add_controller(tab_drop(shared, |_, dragged, _| {
        drop_event(dragged, None, 0.0, 0.0)
    }));
    let scrolled = gtk::ScrolledWindow::builder()
        .hscrollbar_policy(gtk::PolicyType::Never)
        .vexpand(true)
        .child(&list)
        .build();
    scrolled.add_controller(empty_double_click(shared));
    menu.attach(&scrolled);
    (scrolled, selection)
}

fn tree_model(selection: &gtk::SingleSelection) -> Option<gtk::TreeListModel> {
    selection.model().and_downcast::<gtk::TreeListModel>()
}

/// The tabs whose branch the snapshot has folded.
pub(super) fn folded(rows: &[TabRow]) -> HashSet<TabId> {
    rows.iter()
        .filter(|row| row.collapsed)
        .map(|row| row.id)
        .collect()
}

/// Every visible parent expanded or folded as `collapsed` says. Expanding a
/// row inserts its children right after it, so one pass reaches every
/// level (children shown again by the user's unfolding get theirs too).
fn apply_expansion(model: &gtk::TreeListModel, collapsed: &HashSet<TabId>) {
    let mut i = 0;
    while let Some(row) = model.row(i) {
        if row.is_expandable()
            && let Some(cell) = cell_of_row(&row)
        {
            let open = !collapsed.contains(&cell.row.borrow().id);
            if row.is_expanded() != open {
                row.set_expanded(open);
            }
        }
        i += 1;
    }
}

fn rebuild(tree: &mut Tree, snap: &TreeSnapshot, selection: &gtk::SingleSelection) {
    let depths: Vec<usize> = snap.rows.iter().map(|row| row.depth).collect();
    let parent_of = parents(&depths);
    let mut has_kids = vec![false; snap.rows.len()];
    for p in parent_of.iter().flatten() {
        has_kids[*p] = true;
    }
    let stores: Vec<Option<gio::ListStore>> = has_kids
        .iter()
        .map(|&kids| kids.then(gio::ListStore::new::<glib::BoxedAnyObject>))
        .collect();
    let root = gio::ListStore::new::<glib::BoxedAnyObject>();
    tree.items.clear();
    for (i, row) in snap.rows.iter().enumerate() {
        let cell = Rc::new(RowCell {
            row: RefCell::new(row.clone()),
            children: stores[i].clone(),
        });
        let object = glib::BoxedAnyObject::new(cell);
        tree.items.insert(row.id, object.clone());
        match parent_of[i].and_then(|p| stores[p].as_ref()) {
            Some(store) => store.append(&object),
            None => root.append(&object),
        }
    }
    let model = gtk::TreeListModel::new(root, false, false, |object| {
        cell_of(object)
            .and_then(|cell| cell.children.clone())
            .map(|store| store.upcast())
    });
    selection.set_model(Some(&model));
    apply_expansion(&model, &folded(&snap.rows));
}

fn select(selection: &gtk::SingleSelection, selected: Option<TabId>) {
    let position = selected.and_then(|id| {
        (0..selection.n_items()).find(|&i| {
            selection
                .item(i)
                .and_downcast::<gtk::TreeListRow>()
                .and_then(|row| cell_of_row(&row))
                .is_some_and(|cell| cell.row.borrow().id == id)
        })
    });
    let position = position.unwrap_or(gtk::INVALID_LIST_POSITION);
    if selection.selected() != position {
        selection.set_selected(position);
    }
}

/// Redraw the sidebar from a snapshot, without echoing a `SelectRequested`.
pub(super) fn render(
    tree: &mut Tree,
    snap: &TreeSnapshot,
    selection: &gtk::SingleSelection,
    shared: &Shared,
) {
    shared.syncing.set(true);
    if same_shape(&tree.rows, &snap.rows) && tree_model(selection).is_some() {
        for (old, new) in tree.rows.iter().zip(&snap.rows) {
            if old != new {
                if let Some(cell) = tree
                    .items
                    .get(&new.id)
                    .and_then(|o| cell_of(o.upcast_ref()))
                {
                    cell.row.replace(new.clone());
                }
                shared.rows.refresh(new);
            }
        }
        if let Some(model) = tree_model(selection) {
            apply_expansion(&model, &folded(&snap.rows));
        }
    } else {
        rebuild(tree, snap, selection);
    }
    select(selection, snap.selected);
    shared.syncing.set(false);
    tree.rows = snap.rows.clone();
}

#[cfg(test)]
mod tests {
    use super::*;

    fn row(id: u64, depth: usize, has_children: bool) -> TabRow {
        TabRow {
            id: TabId { id },
            depth,
            title: String::new(),
            uri: String::new(),
            loading: false,
            progress: None,
            crashed: false,
            has_children,
            collapsed: false,
            unloaded: false,
            container: String::new(),
            audio: false,
            muted: false,
            pinned: false,
        }
    }

    #[test]
    fn the_row_menu_pins_an_unpinned_tab_and_unpins_a_pinned_one() {
        assert_eq!(pin_label(false), "Pin tab");
        assert_eq!(pin_label(true), "Unpin tab");
        assert_eq!(
            pin_clicked(Some(TabId { id: 3 })),
            Some(UiEvent::PinToggled(TabId { id: 3 }))
        );
        assert_eq!(pin_clicked(None), None);
    }

    #[test]
    fn the_speaker_shows_while_playing_or_muted_and_its_click_toggles_mute() {
        let mut r = row(1, 0, false);
        assert_eq!(speaker(&r), None);
        r.audio = true;
        assert_eq!(speaker(&r).map(|s| s.0), Some("audio-volume-high-symbolic"));
        r.muted = true;
        assert_eq!(
            speaker(&r).map(|s| s.0),
            Some("audio-volume-muted-symbolic")
        );
        r.audio = false;
        assert_eq!(
            speaker(&r).map(|s| s.0),
            Some("audio-volume-muted-symbolic")
        );
        assert_eq!(
            speaker_clicked(Some(TabId { id: 1 })),
            Some(UiEvent::MuteToggled(TabId { id: 1 }))
        );
        assert_eq!(speaker_clicked(None), None);
    }

    #[test]
    fn folded_lists_the_collapsed_rows() {
        let mut rows = vec![row(1, 0, true), row(2, 1, true), row(3, 2, false)];
        rows[1].collapsed = true;
        assert_eq!(folded(&rows), HashSet::from([TabId { id: 2 }]));
        assert!(folded(&[]).is_empty());
    }

    #[test]
    fn parents_follow_depth_first_order() {
        // 0
        // ├ 1
        // │ └ 2
        // └ 3
        // 4
        // ├ 5 (depth 2 under a depth-0 row: hangs off 4)
        assert_eq!(
            parents(&[0, 1, 2, 1, 0, 2]),
            vec![None, Some(0), Some(1), Some(0), None, Some(4)]
        );
        assert!(parents(&[]).is_empty());
    }

    #[test]
    fn shape_ignores_content_but_not_structure() {
        let a = vec![row(1, 0, true), row(2, 1, false)];
        let mut b = a.clone();
        b[1].title = "changed".into();
        b[1].loading = true;
        assert!(same_shape(&a, &b));
        let mut c = a.clone();
        c[1].depth = 0;
        assert!(!same_shape(&a, &c));
        let mut d = a.clone();
        d[0].has_children = false;
        assert!(!same_shape(&a, &d));
        assert!(!same_shape(&a, &a[..1]));
    }

    #[test]
    fn a_row_splits_into_thirds_for_drops() {
        assert_eq!(place_at(0.0, 30.0), DropPlace::Before);
        assert_eq!(place_at(9.9, 30.0), DropPlace::Before);
        assert_eq!(place_at(10.0, 30.0), DropPlace::Into);
        assert_eq!(place_at(19.9, 30.0), DropPlace::Into);
        assert_eq!(place_at(20.0, 30.0), DropPlace::After);
        assert_eq!(place_at(30.0, 30.0), DropPlace::After);
        assert_eq!(place_at(5.0, 0.0), DropPlace::Into);
    }

    #[test]
    fn drops_become_move_requests_except_on_the_own_row() {
        let two = TabId { id: 2 };
        assert_eq!(
            drop_event(1, Some(two), 25.0, 30.0),
            Some(UiEvent::MoveRequested {
                tab: TabId { id: 1 },
                target: Some(two),
                place: DropPlace::After
            })
        );
        assert_eq!(drop_event(2, Some(two), 15.0, 30.0), None);
        assert_eq!(
            drop_event(2, None, 0.0, 0.0),
            Some(UiEvent::MoveRequested {
                tab: two,
                target: None,
                place: DropPlace::After
            })
        );
    }

    #[test]
    fn a_double_click_on_empty_space_opens_a_tab() {
        assert_eq!(click_event(2, false), Some(UiEvent::NewTabRequested));
        // On a row (or the scrollbar): the row's own behaviour, no tab.
        assert_eq!(click_event(2, true), None);
        // A single or a triple click: nothing.
        assert_eq!(click_event(1, false), None);
        assert_eq!(click_event(3, false), None);
    }

    #[test]
    fn a_middle_click_on_a_row_closes_its_tab() {
        assert_eq!(
            middle_clicked(Some(TabId { id: 4 })),
            Some(UiEvent::CloseRequested(TabId { id: 4 }))
        );
        assert_eq!(middle_clicked(None), None);
    }

    #[test]
    fn label_falls_back_to_the_uri_then_a_placeholder() {
        let mut r = row(1, 0, false);
        assert_eq!(label_of(&r), "New tab");
        r.uri = "https://example.org/".into();
        assert_eq!(label_of(&r), "https://example.org/");
        r.title = "Example".into();
        assert_eq!(label_of(&r), "Example");
    }
}
