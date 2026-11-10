package main

import "starkad:render"

BG          :: render.Color{9, 11, 16, 255}
BG_2        :: render.Color{12, 15, 22, 255}
PANEL       :: render.Color{18, 21, 29, 255}
PANEL_2     :: render.Color{22, 26, 36, 255}
PANEL_3     :: render.Color{27, 32, 44, 255}
BORDER      :: render.Color{36, 42, 54, 255}
BORDER_SOFT :: render.Color{28, 33, 43, 255}
TEXT        :: render.Color{232, 235, 242, 255}
TEXT_MUTED  :: render.Color{160, 169, 188, 255}
TEXT_DIM    :: render.Color{128, 138, 158, 255}
ACCENT      :: render.Color{124, 92, 255, 255}
ACCENT_2    :: render.Color{34, 211, 238, 255}
ACCENT_DARK :: render.Color{88, 64, 200, 255}
GREEN       :: render.Color{52, 211, 153, 255}
RED         :: render.Color{248, 113, 113, 255}
AMBER       :: render.Color{251, 191, 36, 255}
WHITE       :: render.Color{255, 255, 255, 255}

TOP_H       :: 72
SIDEBAR_W   :: 256
INSPECTOR_W :: 360

// Shared layout rhythm for Settings and path-bearing editor controls.
UI_SECTION_GAP      :: 28
UI_LABEL_GAP        :: 12
UI_CARD_PAD         :: 16
UI_CARD_RADIUS      :: 10
UI_CONTROL_H        :: 34
UI_TOGGLE_H         :: 40

// Chrome is allowed to grow physically with UI scale, but slower than the
// content: otherwise a fixed logical sidebar eats the deck at high scale.
ui_sidebar_w :: proc(scale: f32) -> f32 {
	return clamp(256.0 - (scale - 1.0) * 110.0, 196.0, 256.0)
}

ui_inspector_w :: proc(scale: f32) -> f32 {
	return clamp(360.0 - (scale - 1.0) * 190.0, 260.0, 360.0)
}

Modal :: enum {
	None,
	Action_Palette,
	Settings,
	Plugins,
	Plugin_Browser,
	New_Page,
	Delete_Page,
	Delete_Profile,
	Plugin_Info,
	Delete_Plugin,
	Icon_Picker,
	Screensaver_Preview,
	Triggers,
	Bundle_Preview,
	Doctor,
	Input_Test,
}

Settings_Tab :: enum u8 {
	General,
	Device,
	Screensaver,
	Automation,
	Data,
	System,
}

Nav_Region :: enum u8 {
	None,
	Deck,
	Pages,
	Profiles,
	Palette,
}

Field :: enum {
	None,
	Label,
	Command,
	Hotkey,
	Target,
	Text,
	Page_Name,
	New_Page,
	Search,
	Plugin_Dir,
	Plugin_URL,
	Key_Image,
	Profile_Name,
	App_Match,
	Plugin_Settings,
	Screen_Source,
	State_Command,
	State_Var,
	State_Value,
	Icon_On,
	Label_On,
	Bg_On,
	Fg_On,
	Step_Label,
	Step_Icon,
	Step_Bg,
	Trigger_Name,
	Trigger_Interval,
	Trigger_Key,
	Trigger_Repeat,
	Trigger_Variable,
	Trigger_Value,
	Bundle_Path,
	Input_Test,
}
