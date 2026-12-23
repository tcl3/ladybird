/*
 * Copyright (c) 2026-present, the Ladybird developers.
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//! Backgrounds of table rows, row groups, columns and column groups.

use crate::painting::record::trace::Observer;

use crate::css::css_enums::visibility;
use crate::css::display::FfiDisplay;
use crate::layout::LayoutNodeArena;
use crate::layout::fragment_tree::{FragmentLink, LinkChange};
use crate::layout::node_data::{NodeFlag, NodeSlotId};
use crate::painting::border_radii::BorderRadii;
use crate::painting::display_list::builder::PendingInlineClip;
use crate::painting::paint_order;
use crate::painting::paint_read::PaintRead;
use crate::painting::paintable_geometry;
use crate::painting::record::PaintRecorder;
use crate::painting::record::change_ticks::{OwnInkOverflow, RowPaintChange};
use crate::painting::record::paint::background::paint_resolved_background;
use crate::painting::record::paint::background_resolution::{BackgroundPaintInputs, resolve_background_layers};
use crate::painting::style_queries;

/// Whether a box with this display is a table part whose background is painted in the cells that originate in it:
/// a row, a row group, a column or a column group.
pub(crate) fn paints_background_in_cells(display: FfiDisplay) -> bool {
    display.is_table_row()
        || display.is_table_row_group_kind()
        || display.is_table_column()
        || display.is_table_column_group()
}

/// Whether a hidden box is a table part whose background still shows in the visible cells that originate in it.
pub(crate) fn shows_background_while_hidden(arena: &impl PaintRead, node: NodeSlotId) -> bool {
    paints_background_in_cells(style_queries::display(arena, node)) && !style_queries::is_fully_transparent(arena, node)
}

/// https://drafts.csswg.org/css-tables-3/#drawing-cell-backgrounds
fn cell_shows_backgrounds(arena: &impl PaintRead, cell: NodeSlotId) -> bool {
    // Anonymous table-cells added by the missing cells fixup step do not render any of their backgrounds.
    arena.node_flags_if_live(cell) & NodeFlag::IsMissingTableCell as u32 == 0
        && arena
            .node_style_if_live(cell)
            .is_some_and(|style| style.visibility() == visibility::VISIBLE)
}

/// Paints the background of a table row, row group, column or column group.
///
/// CSS 2.2 §17.5.1 stacks these between the table and the cells, and for each of them "the background covers exactly
/// the full area of all cells that originate in the [row, column or group], even if they span outside [it], but this
/// difference in area does not affect background image positioning".
/// https://www.w3.org/TR/CSS22/tables.html#table-layers
/// In the separated borders model the spacing between cells is not covered: "In this space, the row, column, row
/// group, and column group backgrounds are invisible, allowing the table background to show through."
/// https://www.w3.org/TR/CSS22/tables.html#separated-borders
/// So the background layers are resolved against the part's own box and painted once per originating cell that shows
/// backgrounds, clipped to that cell's border box.
pub(crate) fn paint_table_part_background<O: Observer>(recorder: &mut PaintRecorder<'_, O>, paintable: NodeSlotId) {
    let layout_arena = recorder.source;
    let Some(style) = layout_arena.node_style_if_live(paintable) else {
        return;
    };
    let part_rect = paintable_geometry::absolute_border_box_rect(layout_arena, paintable);
    let resolved = resolve_background_layers(
        recorder,
        paintable,
        style,
        paintable,
        libgfx_rust::Color(style.background_color()),
        style.background().background_color_clip,
        part_rect,
        BorderRadii::default(),
        None,
    );
    let mut inputs = BackgroundPaintInputs {
        part: crate::painting::visual_context::BackgroundPart::Box,
        resolved,
        border_radii: BorderRadii::default(),
        image_rendering: style.image_rendering(),
        is_root_element: false,
        visible_device_rect: None,
    };
    for cell in originating_cells(layout_arena, paintable) {
        if !cell_shows_backgrounds(layout_arena, cell) {
            continue;
        }
        let cell_rect = paintable_geometry::absolute_border_box_rect(layout_arena, cell);
        let cell_device_rect = recorder.converter.rounded_device_rect(cell_rect);
        inputs.part = crate::painting::visual_context::BackgroundPart::Cell(cell.index);
        inputs.visible_device_rect = Some(cell_device_rect);
        let clip_rect = cell_device_rect.to_float();
        recorder.record_with_inline_clips(&[PendingInlineClip::intersecting_float_rect(clip_rect)], |recorder| {
            paint_resolved_background(recorder, paintable, &inputs);
        });
    }
}

/// The cells that originate in a table row, row group, column or column group, in paint order.
pub(crate) fn originating_cells(arena: &impl PaintRead, part: NodeSlotId) -> Vec<NodeSlotId> {
    let mut cells = Vec::new();
    let display = style_queries::display(arena, part);
    if display.is_table_row() {
        push_cells_of_row(arena, part, &mut cells);
    } else if display.is_table_row_group_kind() {
        paint_order::for_each_paint_child(arena, part, |row| {
            if style_queries::display(arena, row).is_table_row() {
                push_cells_of_row(arena, row, &mut cells);
            }
        });
    } else {
        // A cell originates in a column if the first grid column it occupies belongs to the column box.
        let (start, span) = paintable_geometry::committed_table_column_range(arena, part);
        let Some(table) = table_box_of(arena, part) else {
            return cells;
        };
        for_each_row_of_table(arena, table, |row| {
            paint_order::for_each_paint_child(arena, row, |cell| {
                if !style_queries::display(arena, cell).is_table_cell() {
                    return;
                }
                let (column, _) = paintable_geometry::committed_table_column_range(arena, cell);
                if column >= start && column < start + span {
                    cells.push(cell);
                }
            });
        });
    }
    cells
}

/// The row of the cell that changed last. The cells of a row often change together.
#[derive(Clone, Copy)]
pub(crate) struct RowWithChangedCells {
    row: NodeSlotId,
    table: NodeSlotId,
    own_ink_overflow: OwnInkOverflow,
}

impl LayoutNodeArena {
    pub(crate) fn note_backgrounds_behind_shown_or_hidden_cell_changed(&mut self, cell: NodeSlotId) {
        let (column, _) = paintable_geometry::committed_table_column_range(&self.paintable_rows(), cell);
        self.note_backgrounds_behind_cell_changed(cell, column, OwnInkOverflow::Kept);
    }

    pub(crate) fn note_backgrounds_behind_moved_box_changed(&mut self, node: NodeSlotId) {
        if style_queries::display(&self.paintable_rows(), node).is_table_cell() {
            let (column, _) = paintable_geometry::committed_table_column_range(&self.paintable_rows(), node);
            self.note_backgrounds_behind_cell_changed(node, column, OwnInkOverflow::MayChange);
        }
    }

    /// The table holds the fragments of its cells, so the parts that paint behind them can keep their own.
    pub(crate) fn note_backgrounds_behind_cells_changed_by_commit(
        &mut self,
        node: NodeSlotId,
        link: &FragmentLink,
        change: LinkChange,
    ) {
        let box_changed = change.placement_changed || change.box_properties_changed;
        if !box_changed {
            return;
        }
        if !style_queries::display(&self.paintable_rows(), node).is_table_cell() {
            return;
        }
        let own_ink_overflow = OwnInkOverflow::MayChange;
        // The committed link is still the old one, which can be in another grid column. A new cell has none.
        let (old_column, old_span) = paintable_geometry::committed_table_column_range(&self.paintable_rows(), node);
        let column = link.placement.show_facts().table_column_index;
        self.note_backgrounds_behind_cell_changed(node, column, own_ink_overflow);
        if old_span != 0 && old_column != column {
            self.note_backgrounds_behind_cell_changed(node, old_column, own_ink_overflow);
        }
    }

    /// Notes a box that is about to be unlinked, while the parts it leaves are still its ancestors.
    pub(crate) fn note_backgrounds_behind_leaving_box_changed(&mut self, node: NodeSlotId) {
        if !self.paintable_row_is_populated(node) {
            return;
        }
        let rows = self.paintable_rows();
        let display = style_queries::display(&rows, node);
        let cells = if display.is_table_cell() {
            vec![node]
        } else if display.is_table_row() || display.is_table_row_group_kind() {
            originating_cells(&rows, node)
        } else {
            return;
        };
        drop(rows);
        for cell in cells {
            let (column, _) = paintable_geometry::committed_table_column_range(&self.paintable_rows(), cell);
            self.note_backgrounds_behind_cell_changed(cell, column, OwnInkOverflow::MayChange);
        }
    }

    fn note_backgrounds_behind_cell_changed(
        &mut self,
        cell: NodeSlotId,
        column: u32,
        own_ink_overflow: OwnInkOverflow,
    ) {
        let Some(row) = paint_order::paint_parent(&self.paintable_rows(), cell) else {
            return;
        };
        let noted = self
            .paintable_rows
            .last_row_with_changed_cells
            .filter(|noted| noted.row == row && noted.own_ink_overflow >= own_ink_overflow);
        let table = if let Some(noted) = noted {
            noted.table
        } else {
            let Some(table) = self.note_backgrounds_of_part_and_its_ancestors_changed(row, own_ink_overflow) else {
                return;
            };
            self.paintable_rows.last_row_with_changed_cells = Some(RowWithChangedCells {
                row,
                table,
                own_ink_overflow,
            });
            table
        };
        self.note_column_background_changed(table, column, own_ink_overflow);
    }

    /// Returns the table that the part belongs to.
    fn note_backgrounds_of_part_and_its_ancestors_changed(
        &mut self,
        part: NodeSlotId,
        own_ink_overflow: OwnInkOverflow,
    ) -> Option<NodeSlotId> {
        let mut ancestor = Some(part);
        while let Some(node) = ancestor {
            let rows = self.paintable_rows();
            let display = style_queries::display(&rows, node);
            ancestor = paint_order::paint_parent(&rows, node);
            drop(rows);
            if display.is_table_inside() {
                return Some(node);
            }
            if !paints_background_in_cells(display) {
                return None;
            }
            self.note_paint_change_to_row(node, RowPaintChange::DRAWING, own_ink_overflow);
        }
        None
    }

    fn note_column_background_changed(&mut self, table: NodeSlotId, column: u32, own_ink_overflow: OwnInkOverflow) {
        let columns = self.paintable_rows.tables_with_changed_cells.entry(table).or_default();
        let index = column as usize;
        if columns.len() <= index {
            columns.resize(index + 1, None);
        }
        columns[index] = columns[index].max(Some(own_ink_overflow));
    }

    // Finding the columns walks all children of the table, so this does it once for all cells that changed.
    pub(crate) fn note_backgrounds_of_columns_with_changed_cells(&mut self) {
        if self.paintable_rows.tables_with_changed_cells.is_empty() {
            return;
        }
        self.paintable_rows.last_row_with_changed_cells = None;
        let tables = std::mem::take(&mut self.paintable_rows.tables_with_changed_cells);
        let mut changed_columns = Vec::new();
        let rows = self.paintable_rows();
        for (&table, changes) in &tables {
            for_each_column_of_table(&rows, table, |column| {
                let (start, span) = paintable_geometry::committed_table_column_range(&rows, column);
                let own_ink_overflow = changes.iter().skip(start as usize).take(span as usize).flatten().max();
                changed_columns.extend(own_ink_overflow.map(|&own_ink_overflow| (column, own_ink_overflow)));
            });
        }
        drop(rows);
        for (column, own_ink_overflow) in changed_columns {
            self.note_paint_change_to_row(column, RowPaintChange::DRAWING, own_ink_overflow);
        }
    }
}

fn for_each_column_of_table(arena: &impl PaintRead, table: NodeSlotId, mut visit: impl FnMut(NodeSlotId)) {
    paint_order::for_each_paint_child(arena, table, |child| {
        let display = style_queries::display(arena, child);
        if display.is_table_column() {
            visit(child);
        } else if display.is_table_column_group() {
            visit(child);
            paint_order::for_each_paint_child(arena, child, &mut visit);
        }
    });
}

fn push_cells_of_row(arena: &impl PaintRead, row: NodeSlotId, cells: &mut Vec<NodeSlotId>) {
    paint_order::for_each_paint_child(arena, row, |cell| {
        if style_queries::display(arena, cell).is_table_cell() {
            cells.push(cell);
        }
    });
}

/// The rows of a table box: the children of its row groups and its own child rows, in tree order.
fn for_each_row_of_table(arena: &impl PaintRead, table: NodeSlotId, mut callback: impl FnMut(NodeSlotId)) {
    paint_order::for_each_paint_child(arena, table, |child| {
        let display = style_queries::display(arena, child);
        if display.is_table_row() {
            callback(child);
        } else if display.is_table_row_group_kind() {
            paint_order::for_each_paint_child(arena, child, |row| {
                if style_queries::display(arena, row).is_table_row() {
                    callback(row);
                }
            });
        }
    });
}

/// The table box that a column or column group box belongs to.
fn table_box_of(arena: &impl PaintRead, part: NodeSlotId) -> Option<NodeSlotId> {
    let mut ancestor = paint_order::paint_parent(arena, part);
    while let Some(node) = ancestor {
        if style_queries::display(arena, node).is_table_inside() {
            return Some(node);
        }
        ancestor = paint_order::paint_parent(arena, node);
    }
    None
}
