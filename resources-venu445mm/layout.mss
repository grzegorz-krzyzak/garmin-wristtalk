/* The Venu 4 45 mm: its START hint (x 360 in the watch's own place, an arc further in than on the other 454
   screens) touched the command bubble's right side at 0.86 of the width (1 px apart in the simulator) - the same
   corrections as the fēnix 9 Pro 51 mm's (its hint at x 353):
   - the command's right side in by 12 px: the gap to the hint as on the fēnix 8 (6 px at 280), scaled;
   - the reply's left side and the scroll bar in, the bubbles about mirrored;
   - the bubbles' text narrower, the widest bubble 0.88 of the room between the two sides, as on every watch. */
tune_command_right { px: -12; }
tune_reply_left { px: 12; }
tune_scroll_x { px: 16; }
tune_bubble_text { px: -24; }
