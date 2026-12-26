/* The fēnix 8 47/51 mm: its START hint (the profile's place x 353, y 77 - as the fēnix 9 Pro 51 mm's; the solid arc visible
   from x 377) came 7 px from the command bubble's top right corner in the simulator - less than the gap on the fēnix 8 (6 px at 280, about 10 at
   454). The same corrections as the Venu 4 45 mm's and the fēnix 9 Pro 51 mm's:
   - the command's right side in by 12 px;
   - the reply's left side and the scroll bar in, the bubbles about mirrored;
   - the bubbles' text narrower, the widest bubble 0.88 of the room between the two sides, as on every watch. */
tune_command_right { px: -12; }
tune_reply_left { px: 12; }
tune_scroll_x { px: 16; }
tune_bubble_text { px: -24; }
