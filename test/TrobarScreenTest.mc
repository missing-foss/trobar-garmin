// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Test;
using Toybox.Lang;
using Toybox.Graphics;
using Toybox.StringUtil;
using Toybox.System;

// The status screens' layout arithmetic. What it looks like on the watch
// can only be judged there; these pin the pieces that decide it.

(:test)
function testUsableWidthNarrowsAwayFromTheCentreOfARoundDisplay(logger as Test.Logger) as Lang.Boolean {
    // fenix 5 plus: 240x240. A line through the centre has the full width
    // less the margins; one 60px off-centre has the circle's chord there:
    // 2 * sqrt(120^2 - 60^2) = 207.8.
    Test.assertEqual(TrobarScreen.usableWidth(240, 240, 0, true), 240 - 2 * TrobarScreen.SIDE_MARGIN);
    Test.assertEqual(TrobarScreen.usableWidth(240, 240, 60, true), 207 - 2 * TrobarScreen.SIDE_MARGIN);
    Test.assert(TrobarScreen.usableWidth(240, 240, 90, true) < TrobarScreen.usableWidth(240, 240, 60, true));
    return true;
}

(:test)
function testUsableWidthIsTheFullWidthOnARectangularDisplay(logger as Test.Logger) as Lang.Boolean {
    Test.assertEqual(TrobarScreen.usableWidth(200, 260, 100, false), 200 - 2 * TrobarScreen.SIDE_MARGIN);
    return true;
}

(:test)
function testUsableWidthNeverGoesBelowZero(logger as Test.Logger) as Lang.Boolean {
    // A block taller than the display: the chord shrinks to nothing, and
    // the margins must not take it negative.
    Test.assertEqual(TrobarScreen.usableWidth(240, 240, 500, true), 0);
    return true;
}

(:test)
function testUsableWidthUsesTheShorterSideAsTheDiameter(logger as Test.Logger) as Lang.Boolean {
    Test.assertEqual(TrobarScreen.usableWidth(260, 240, 0, true), 240 - 2 * TrobarScreen.SIDE_MARGIN);
    return true;
}

(:test)
function testLineCount(logger as Test.Logger) as Lang.Boolean {
    Test.assertEqual(TrobarScreen.lineCount(""), 0);
    Test.assertEqual(TrobarScreen.lineCount("one line"), 1);
    Test.assertEqual(TrobarScreen.lineCount("first\nsecond\nthird"), 3);
    return true;
}

// The sync screen's pointer needs two lines at the width that screen gets on
// a fenix 5 plus, and has a two-line budget: it must come back whole, on two
// lines, not cut to one line and an ellipsis. Its fonts and screen are that
// watch's, so it is built for that watch only (monkey.jungle).
(:test, :fenix5plusOnly)
function testFitGivesATextItsWholeLineBudget(logger as Test.Logger) as Lang.Boolean {
    var lineHeight = Graphics.getFontHeight(TrobarScreen.TEXT_FONT);
    var titleHeight = Graphics.getFontHeight(TrobarScreen.TITLE_FONT);
    var lines = TrobarScreen.MAX_STATUS_LINES + TrobarScreen.MAX_HINT_LINES;
    var width = TrobarScreen.usableWidth(240, 240, (titleHeight + lines * lineHeight) / 2, true);
    var text = "Sync status: see web UI";
    var fitted = TrobarScreen.fit(text, width, TrobarScreen.MAX_HINT_LINES, lineHeight);
    Test.assertEqual(TrobarScreen.lineCount(fitted), 2);
    // Nothing cut: with its line break back to a space it is the whole text.
    var chars = fitted.toCharArray();
    for (var i = 0; i < chars.size(); i++) {
        if (chars[i] == '\n') {
            chars[i] = ' ';
        }
    }
    Test.assertEqual(StringUtil.charArrayToString(chars), text);
    return true;
}

// On whatever watch this runs on, at that watch's own screen: the sync
// screen's pointer comes back whole, within its line budget.
(:test)
function testThePointerFitsWholeOnThisWatch(logger as Test.Logger) as Lang.Boolean {
    var settings = System.getDeviceSettings();
    var lineHeight = Graphics.getFontHeight(TrobarScreen.TEXT_FONT);
    var titleHeight = Graphics.getFontHeight(TrobarScreen.TITLE_FONT);
    var lines = TrobarScreen.MAX_STATUS_LINES + TrobarScreen.MAX_HINT_LINES;
    var width = TrobarScreen.usableWidth(settings.screenWidth, settings.screenHeight,
        (titleHeight + lines * lineHeight) / 2, TrobarScreen.isRound());
    var text = "Sync status: see web UI";
    var fitted = TrobarScreen.fit(text, width, TrobarScreen.MAX_HINT_LINES, lineHeight);
    logger.debug("width " + width + ": " + TrobarScreen.lineCount(fitted) + " line(s)");
    Test.assert(TrobarScreen.lineCount(fitted) <= TrobarScreen.MAX_HINT_LINES);
    var chars = fitted.toCharArray();
    for (var i = 0; i < chars.size(); i++) {
        if (chars[i] == '\n') {
            chars[i] = ' ';
        }
    }
    Test.assertEqual(StringUtil.charArrayToString(chars), text);
    return true;
}
