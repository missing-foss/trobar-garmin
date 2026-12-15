// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Graphics;
using Toybox.Lang;
using Toybox.Math;
using Toybox.System;
using Toybox.WatchUi;

// The one layout both status screens use: the app name, the status text,
// and an optional hint, as a single block centred on the display.
//
// Two things went wrong with the old fixed layout (a line every 20px at
// h/2 - 20, h/2, h/2 + 20), both seen on a real fenix 5 plus in French:
// - Each line was drawn on one line whatever its length, so a status wider
//   than the display lost both ends. Here every text is wrapped with
//   Graphics.fitTextToArea to the width the round display actually has at
//   the block's top and bottom edge (dc.getWidth() is the bounding square,
//   not the visible circle), and truncated with an ellipsis past its line
//   budget rather than clipped.
// - 20px is less than FONT_SMALL's height, and each drawText painted a
//   black background box, so the status line covered the bottom of the
//   title. Lines are now spaced by the fonts' real heights and drawn on a
//   transparent background.
module TrobarScreen {

    const TITLE_FONT = Graphics.FONT_SMALL;
    const TEXT_FONT = Graphics.FONT_XTINY;
    const MAX_STATUS_LINES = 3;
    const MAX_HINT_LINES = 2;
    // The third block: the sync screen's track count since Sync now went
    // (trobar-garmin#24); the playback screen leaves it empty.
    const MAX_ACTION_LINES = 2;
    // Kept clear of the bezel on each side of every line.
    const SIDE_MARGIN = 6;

    function draw(dc as Graphics.Dc, status as Lang.String, hint as Lang.String,
                  action as Lang.String) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);

        var w = dc.getWidth();
        var h = dc.getHeight();
        var titleHeight = dc.getFontHeight(TITLE_FONT);
        var lineHeight = dc.getFontHeight(TEXT_FONT);

        // The width is decided for the tallest block this screen can
        // draw, so wrapping never has to be redone once the real line
        // count is known: a shorter block only sits nearer the centre,
        // where the display is wider.
        var maxLines = MAX_STATUS_LINES + (hint.equals("") ? 0 : MAX_HINT_LINES)
            + (action.equals("") ? 0 : MAX_ACTION_LINES);
        var width = usableWidth(w, h, (titleHeight + maxLines * lineHeight) / 2, isRound());

        var statusText = fit(status, width, MAX_STATUS_LINES, lineHeight);
        var hintText = hint.equals("") ? "" : fit(hint, width, MAX_HINT_LINES, lineHeight);
        var actionText = action.equals("") ? "" : fit(action, width, MAX_ACTION_LINES, lineHeight);
        var lines = lineCount(statusText) + lineCount(hintText) + lineCount(actionText);

        var y = (h - (titleHeight + lines * lineHeight)) / 2;
        dc.drawText(w / 2, y, TITLE_FONT, WatchUi.loadResource(Rez.Strings.AppName),
            Graphics.TEXT_JUSTIFY_CENTER);
        y += titleHeight;
        dc.drawText(w / 2, y, TEXT_FONT, statusText, Graphics.TEXT_JUSTIFY_CENTER);
        y += lineCount(statusText) * lineHeight;
        if (!hintText.equals("")) {
            dc.drawText(w / 2, y, TEXT_FONT, hintText, Graphics.TEXT_JUSTIFY_CENTER);
            y += lineCount(hintText) * lineHeight;
        }
        if (!actionText.equals("")) {
            dc.drawText(w / 2, y, TEXT_FONT, actionText, Graphics.TEXT_JUSTIFY_CENTER);
        }
    }

    function isRound() as Lang.Boolean {
        return System.getDeviceSettings().screenShape == System.SCREEN_SHAPE_ROUND;
    }

    // The width a line may use when it lies up to `halfHeight` pixels
    // above or below the centre. On a round display that is the circle's
    // chord at that distance; otherwise the full width. Never below zero.
    function usableWidth(w as Lang.Number, h as Lang.Number, halfHeight as Lang.Number,
                         round as Lang.Boolean) as Lang.Number {
        var width = w;
        if (round) {
            var r = (w < h ? w : h) / 2;
            var d = halfHeight < r ? halfHeight : r;
            width = (2 * Math.sqrt(r * r - d * d)).toNumber();
        }
        width -= 2 * SIDE_MARGIN;
        return width > 0 ? width : 0;
    }

    // `text` wrapped to `width` and cut, with an ellipsis, to at most
    // `maxLines` lines of `lineHeight`. If the platform can't fit even a
    // fragment it returns null; the unwrapped text is then drawn as before,
    // clipped rather than lost.
    //
    // fitTextToArea needs more than maxLines times the font's height to lay
    // out maxLines lines: given exactly that, a text needing two lines came
    // back as one line and an ellipsis. Half a line more lets the last line
    // in and can never make room for an extra one, since the platform's
    // line pitch is evidently more than the font height.
    function fit(text as Lang.String, width as Lang.Number, maxLines as Lang.Number,
                 lineHeight as Lang.Number) as Lang.String {
        var fitted = Graphics.fitTextToArea(text, TEXT_FONT, width, maxLines * lineHeight + lineHeight / 2, true);
        return fitted != null ? fitted : text;
    }

    // Lines in a wrapped text: one more than its newlines, none if empty.
    function lineCount(text as Lang.String) as Lang.Number {
        if (text.equals("")) {
            return 0;
        }
        var count = 1;
        var chars = text.toCharArray();
        for (var i = 0; i < chars.size(); i++) {
            if (chars[i] == '\n') {
                count++;
            }
        }
        return count;
    }
}
