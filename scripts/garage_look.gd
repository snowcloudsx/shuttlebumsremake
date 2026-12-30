class_name GarageLook
extends RefCounted
## What the rider wears and how the bike is painted: stock kits, the player's own design,
## saving to user://garage.cfg and pushing it onto the rider materials and the V10.

const SAVE_PATH := "user://garage.cfg"

## Hand-painted artwork layers drawn over the clothing pattern. Each texture has the front
## of the body in its left half and the back in its right half, projected straight on in
## rest pose: x in [-xr, xr], y from y1 (top row) down to y0. See garage_cloth.gdshader.
const ART := {
	"shirt": {"size": Vector2i(512, 256), "xr": 0.34, "y0": 0.84, "y1": 1.56, "path": "user://garage_art_shirt.png"},
	"pants": {"size": Vector2i(512, 512), "xr": 0.25, "y0": 0.06, "y1": 1.10, "path": "user://garage_art_pants.png"},
	# full-face lid: wrapped round the head instead (RiderSkin.helmet_art_uv)
	"helmet": {"size": Vector2i(512, 256), "wrap": true, "path": "user://garage_art_helmet.png"},
	# knit beanie: round the head (front in the middle), crown at the top, cuff at the bottom
	"beanie": {"size": Vector2i(512, 256), "wrap": true, "path": "user://garage_art_beanie.png"},
}
## Full-face helmet paint keys (reset to stock by every stock kit unless the kit sets them).
const FH_KEYS := ["fh_shell_on", "fh_shell", "fh_accent_on", "fh_accent", "fh_clean", "fh_stickers", "fh_finish"]

## (new styles go at the end: the numbers are saved, and sent to other riders)
const NO_SHIRT := 4
const TOP_STYLES := ["Tee", "Long-sleeve jersey", "Long tee", "Hoodie", "No Shirt"]
const TOP_PATTERNS := ["Solid", "Chest band", "Hoops", "Contrast sleeves", "Shoulder yoke",
	"Side panels", "Sash", "Pinstripes", "Split", "Camo", "Fade"]
const BOTTOM_PATTERNS := ["Solid", "Side stripe", "Knee panels", "Two-tone", "Camo"]
const BOTTOM_STYLES := ["Riding pants", "Baggy jeans", "Work pants", "Baggy shorts", "Slim riding pants", "Trail pants", "Shorts"]
const SHOE_STYLES := ["Riding shoes", "MTB shoes", "MX boots"]
const BOOT_FITS := ["Tucked", "Untucked"]            # long trousers with MX boots ("boot_fit")
## What garage_cloth.gdshader draws each of them as ("fabric"), and how freely the anchored ones move.
const TOP_FABRIC := [0, 0, 0, 2]
const TOP_CUFF := [RiderSkin.SH_Y - 0.192, RiderSkin.WR_Y + 0.085, 1.235, 0.915]      # how high the cuff's colour reaches
const BOTTOM_FABRIC := [0, 1, 2, 3, 0, 2, 3]
const BOTTOM_GIVE := [1.0, 1.0, 1.0, 1.0, 0.42, 1.0, 0.4]      # (shorts: 3 cm of room over the knee)
const ARMOR := ["None", "Chest protector", "Knee pads", "Chest protector + knee pads"]
## Garage keys that change the rider's geometry (RiderSkin.style; a change rebuilds the mesh).
const HOODIE_STANDARD := 0
const HOODIE_LAB := 2
const GEOMETRY_KEYS := ["top_style", "hoodie_model", "goggles_on", "helmet", "bottom_style", "armor", "hair_style", "beanie_cuff", "top_fit", "bottom_fit", "shoe_style", "boot_fit"]
## Hair (personal: stock kits leave it alone).
const HAIR_STYLES := ["Buzzed", "Short", "Flow", "Long"]
## Gear every stock kit resets unless it sets it.
const GEAR_KEYS := ["bottom_style", "armor", "armor_a", "armor_b", "shoe_style", "shoe_trim"]
## Headwear choices as saved / sent ("helmet": 0 full face, 2 beanie, 3 with pom-pom). 1 was the
## built half shell, removed 2026-12-20 (user): it shows as the full face (see geometry_style).
const POC := 4
const HELMETS := ["Full face", "Loam", "Beanie", "Beanie with pom-pom"]
const HELMET_IDS := [0, POC, 2, 3]
const BEANIE_PATTERNS := ["Solid", "Contrast cuff", "Stripes", "Cuff stripe"]
## beanie_cuff: 1 a folded-up cuff, 0 a toque (no fold, a plain ribbed hem).
const BEANIE_STYLES := ["Toque (no fold)", "Beanie (folded cuff)"]
const FINISHES := ["Stock", "Gloss", "Satin", "Matte"]
const FINISH_ROUGH := [-1.0, 0.18, 0.45, 0.85]

## Colour swatches offered in the Garage (plus a free picker).
const SWATCHES := ["#f2f2ef", "#b9bcbf", "#5d6166", "#151618", "#d52a1e", "#f06a1d", "#f3c227",
	"#c6e43a", "#3fa34d", "#2f6b4f", "#24b5b0", "#2a7de1", "#1d2f6b", "#7a3fc4", "#e0559b",
	"#8a5a3b", "#c9a26b", "#556b2f"]
const SKIN_TONES := ["#f1d0b8", "#dba98a", "#c98d6a", "#a26a4a", "#7a4b32", "#4e2f20"]

## Everything with a default (the look from the videos: white tee, black trousers, full face).
const DEFAULT := {
	"kit": 0, "name": "My outfit",
	"hoodie_model": HOODIE_STANDARD,
	"top_style": 0, "top_pattern": 0, "top_a": "#f0f0ee", "top_b": "#151618", "top_c": "#f06a1d",
	"bottom_pattern": 0, "bottom_a": "#121214", "bottom_b": "#3a3d42", "bottom_c": "#f06a1d",
	"bottom_style": 0, "armor": 0, "armor_a": "#151618", "armor_b": "#f2f2ef",
	"gloves": "#101010", "shoe_style": 0, "boot_fit": 0, "shoes": "#101010", "shoe_trim": "#ecece6", "soles": "#404143",
	"helmet": 0, "helmet_a": "#f2f2f3", "helmet_b": "#0b0b0d",
	"goggles_on": 1, "lens": "#08080a", "goggle": "#0b0b0d",
	"ora_frame": "#ebeced", "ora_strap": "#eaeaea", "ora_logo": "#24262b", "ora_lens": "#6f7177", "ora_tint": 42,
	"poc_shell": "#ebeced", "poc_visor": "#ebeced", "poc_panel": "#1f2123",
	"poc_logo": "#1d1d1f", "poc_strap": "#2b2c30",
	"beanie_a": "#151618", "beanie_b": "#f06a1d", "beanie_pattern": 1, "beanie_cuff": 1, "top_fit": 30, "bottom_fit": 30,
	"fh_shell_on": false, "fh_shell": "#151618", "fh_accent_on": false, "fh_accent": "#c6e43a",
	"fh_clean": false, "fh_stickers": true, "fh_finish": 0,
	"skin": "#dba98a", "hair": "#2a1c14", "hair_style": 1,
	"bike_kit": 0, "frame_on": false, "frame": "#d52a1e", "accent_on": false, "accent": "#151618",
	"decal_on": false, "decal": "#f2f2ef", "fork_on": false, "fork": "#f06a1d", "finish": 0,
	"hub": 0,
	# part colours (Garage > Bike > Part colours; BikeParts.LIST): "" = stock
	"p_grips": "", "p_bar": "", "p_stem": "", "p_levers": "", "p_cables": "", "p_saddle": "",
	"p_seatpost": "", "p_tread": "", "p_sidewall": "", "p_rim": "", "p_spokes": "", "p_hub": "",
	"p_rotor": "", "p_caliper": "", "p_cranks": "", "p_chainring": "", "p_chain": "", "p_cassette": "",
	"p_mech": "", "p_pedals": "", "p_lowers": "", "p_crown": "", "p_stanchion": "", "p_spring": "",
	"p_shock": "",
	"mx_number": 0, "mx_graphic": 0, "mx_tyre": 0, "mx_exhaust": 0,
	"bike_model": 0,            # BikeCatalog list position (older games read only this)
	"bike": "v10",              # BikeCatalog id: which bike, whatever the list order (wins over bike_model)
	# suspension tuning, % of stock (tweak menu > Suspension); not part of paint kits
	"fork_spring": 100, "fork_comp": 100, "fork_reb": 100, "fork_bottom": 100,
	"shock_spring": 100, "shock_comp": 100, "shock_reb": 100, "shock_bottom": 100,
	"fork_travel": 100, "shock_travel": 100,
	# brakes (tweak menu > Ride): 0 combined (bias = front's share, %), 1 separate; power in % of stock
	"brake_mode": 0, "brake_bias": 45, "brake_power": 100, "brake_front": 100, "brake_rear": 100,
	# motor (tweak menu > Ride; only bikes with BikeCatalog "moto"): hp, motor braking in %, and how
	# long the gas in a turn breaks the rear loose, in hundredths of a second (0: never)
	"motor_hp": 80, "motor_regen": 30, "motor_slide": 40,
	"motor_hp_ktm": 57, "motor_hp_crf": 53, "motor_hp_surron": 8,      # (each motorbike's own: BikeCatalog "hp_key")
	"motor_stock": 1,           # which stock values this was saved with (get_look)
}
const MOTOR_KEYS := ["motor_hp", "motor_regen", "motor_slide"]
const BRAKE_MODES := ["Combined", "Separate"]
const BRAKE_KEYS := ["brake_mode", "brake_bias", "brake_power", "brake_front", "brake_rear"]
const SUSPENSION_KEYS := ["fork_spring", "fork_comp", "fork_reb", "fork_bottom",
	"shock_spring", "shock_comp", "shock_reb", "shock_bottom", "fork_travel", "shock_travel"]

## Stock rider kits: name + the keys they set (everything else keeps its value).
const KITS := [
	["Loam Classic", {"top_style": 0, "top_pattern": 0, "top_a": "#f0f0ee", "bottom_pattern": 0,
		"bottom_a": "#121214", "gloves": "#101010", "shoes": "#101010", "soles": "#404143", "helmet": 0}],
	["Race Day", {"top_style": 1, "top_pattern": 1, "top_a": "#1d2f6b", "top_b": "#f2f2ef", "top_c": "#f06a1d",
		"bottom_pattern": 1, "bottom_a": "#1d2f6b", "bottom_c": "#f06a1d", "gloves": "#f2f2ef",
		"shoes": "#151618", "soles": "#f06a1d", "helmet": 0, "fh_shell_on": true, "fh_shell": "#1d2f6b",
		"fh_accent_on": true, "fh_accent": "#f06a1d", "fh_clean": true, "fh_finish": 1}],
	["Hi-Vis", {"top_style": 1, "top_pattern": 4, "top_a": "#c6e43a", "top_b": "#151618", "top_c": "#f2f2ef",
		"bottom_pattern": 2, "bottom_a": "#151618", "bottom_b": "#c6e43a", "gloves": "#c6e43a",
		"shoes": "#151618", "soles": "#c6e43a", "helmet": 0}],
	["Trail Earth", {"top_style": 0, "top_pattern": 0, "top_a": "#556b2f", "bottom_pattern": 0,
		"bottom_a": "#c9a26b", "gloves": "#8a5a3b", "shoes": "#8a5a3b", "soles": "#2a1c14", "helmet": 0,
		"helmet_a": "#c9a26b", "helmet_b": "#2f3a1f"}],
	["Woodland Camo", {"top_style": 1, "top_pattern": 9, "top_a": "#556b2f", "top_b": "#2f3a1f", "top_c": "#8a7a52",
		"bottom_pattern": 4, "bottom_a": "#4a4a30", "bottom_b": "#2f3a1f", "bottom_c": "#7a6a46",
		"gloves": "#2f3a1f", "shoes": "#151618", "soles": "#404143", "helmet": 0}],
	["Retro '96", {"top_style": 1, "top_pattern": 6, "top_a": "#24b5b0", "top_b": "#7a3fc4", "top_c": "#e0559b",
		"bottom_pattern": 3, "bottom_a": "#7a3fc4", "bottom_b": "#24b5b0", "bottom_c": "#e0559b",
		"gloves": "#e0559b", "shoes": "#f2f2ef", "soles": "#24b5b0", "helmet": 0,
		"helmet_a": "#e0559b", "helmet_b": "#24b5b0"}],
	["Team Red", {"top_style": 1, "top_pattern": 5, "top_a": "#d52a1e", "top_b": "#151618", "top_c": "#f2f2ef",
		"bottom_pattern": 1, "bottom_a": "#151618", "bottom_c": "#d52a1e", "gloves": "#d52a1e",
		"shoes": "#151618", "soles": "#d52a1e", "helmet": 0, "fh_shell_on": true, "fh_shell": "#151618",
		"fh_accent_on": true, "fh_accent": "#d52a1e", "fh_clean": true, "fh_stickers": false, "fh_finish": 3}],
	["Pinstripe", {"top_style": 0, "top_pattern": 7, "top_a": "#f2f2ef", "top_b": "#151618",
		"bottom_pattern": 0, "bottom_a": "#5d6166", "gloves": "#151618", "shoes": "#f2f2ef",
		"soles": "#151618", "helmet": 0, "fh_shell_on": true, "fh_shell": "#151618", "fh_accent_on": true, "fh_accent": "#f2f2ef"}],
	["Sunset Fade", {"top_style": 1, "top_pattern": 10, "top_a": "#f06a1d", "top_b": "#7a3fc4",
		"bottom_pattern": 0, "bottom_a": "#1d1530", "gloves": "#f06a1d", "shoes": "#1d1530",
		"soles": "#f06a1d", "helmet": 0, "fh_shell_on": true, "fh_shell": "#1d1530", "fh_accent_on": true,
		"fh_accent": "#f06a1d", "fh_finish": 1}],
	["Moto Steez", {"top_style": 1, "top_pattern": 0, "top_a": "#151618", "bottom_style": 1, "bottom_pattern": 0,
		"bottom_a": "#2b3f63", "armor": 1, "armor_a": "#f2f2ef", "armor_b": "#151618", "gloves": "#f2f2ef",
		"shoes": "#151618", "soles": "#f2f2ef", "helmet": 0, "fh_shell_on": true, "fh_shell": "#f2f2ef",
		"fh_accent_on": true, "fh_accent": "#151618", "fh_finish": 1}],
	["Work Wear", {"top_style": 0, "top_pattern": 0, "top_a": "#3a3d42", "bottom_style": 2, "bottom_pattern": 0,
		"bottom_a": "#a8824f", "armor": 0, "gloves": "#8a5a3b", "shoes": "#5a3a22", "soles": "#c9a26b",
		"helmet": 0, "fh_shell_on": true, "fh_shell": "#2f3a1f", "fh_accent_on": true, "fh_accent": "#151618", "lens": "#c9a227"}],
	["Park Rat", {"top_style": 0, "top_pattern": 0, "top_a": "#f2f2ef", "bottom_style": 3, "bottom_pattern": 0,
		"bottom_a": "#151618", "armor": 2, "armor_a": "#151618", "armor_b": "#5d6166", "gloves": "#151618",
		"shoes": "#151618", "soles": "#f2f2ef", "helmet": 0, "fh_shell_on": true, "fh_shell": "#151618", "fh_accent_on": true, "fh_accent": "#f2f2ef"}],
	["Ice", {"top_style": 1, "top_pattern": 2, "top_a": "#f2f2ef", "top_b": "#a9d8ea",
		"bottom_pattern": 1, "bottom_a": "#f2f2ef", "bottom_c": "#2a7de1", "gloves": "#f2f2ef",
		"shoes": "#f2f2ef", "soles": "#2a7de1", "helmet": 0, "fh_shell_on": true, "fh_shell": "#f2f2ef", "fh_accent_on": true, "fh_accent": "#2a7de1"}],
	# earned (Progress.UNLOCKS): rider level or a gold medal. Kept at the end so saved kit numbers stay put.
	["Mud Season", {"top_style": 1, "top_pattern": 3, "top_a": "#6b4a2b", "top_b": "#c9a26b", "top_c": "#2a1c14",
		"bottom_pattern": 3, "bottom_a": "#3a2a1c", "bottom_b": "#6b4a2b", "gloves": "#c9a26b",
		"shoes": "#3a2a1c", "soles": "#c9a26b", "helmet": 0, "fh_shell_on": true, "fh_shell": "#6b4a2b",
		"fh_accent_on": true, "fh_accent": "#c9a26b", "fh_finish": 3}],
	["Night Shift", {"top_style": 1, "top_pattern": 1, "top_a": "#0e0f11", "top_b": "#39ff6a", "top_c": "#0e0f11",
		"bottom_pattern": 1, "bottom_a": "#0e0f11", "bottom_c": "#39ff6a", "gloves": "#39ff6a",
		"shoes": "#0e0f11", "soles": "#39ff6a", "helmet": 0, "fh_shell_on": true, "fh_shell": "#0e0f11",
		"fh_accent_on": true, "fh_accent": "#39ff6a", "fh_clean": true, "fh_finish": 3}],
	["Aurora", {"top_style": 1, "top_pattern": 10, "top_a": "#1fb5a5", "top_b": "#6a35b8",
		"bottom_pattern": 2, "bottom_a": "#141a2e", "bottom_b": "#1fb5a5", "gloves": "#1fb5a5",
		"shoes": "#141a2e", "soles": "#6a35b8", "helmet": 0, "fh_shell_on": true, "fh_shell": "#141a2e",
		"fh_accent_on": true, "fh_accent": "#1fb5a5", "fh_finish": 1}],
	["Loam Legend", {"top_style": 1, "top_pattern": 5, "top_a": "#151618", "top_b": "#d4743c", "top_c": "#e6b84a",
		"bottom_pattern": 1, "bottom_a": "#151618", "bottom_c": "#e6b84a", "gloves": "#e6b84a",
		"shoes": "#151618", "soles": "#d4743c", "helmet": 0, "fh_shell_on": true, "fh_shell": "#151618",
		"fh_accent_on": true, "fh_accent": "#e6b84a", "fh_clean": true, "fh_finish": 1}],
	["Podium", {"top_style": 1, "top_pattern": 4, "top_a": "#f2f2ef", "top_b": "#e6b84a", "top_c": "#151618",
		"bottom_pattern": 1, "bottom_a": "#f2f2ef", "bottom_c": "#e6b84a", "gloves": "#e6b84a",
		"shoes": "#f2f2ef", "soles": "#e6b84a", "helmet": 0, "fh_shell_on": true, "fh_shell": "#e6b84a",
		"fh_accent_on": true, "fh_accent": "#f2f2ef", "fh_clean": true, "fh_finish": 1}],
]

## Stock bike paints.
const BIKE_KITS := [
	["Stock red", {"frame_on": false, "accent_on": false, "decal_on": false, "fork_on": false, "finish": 0}],
	["Stealth", {"frame_on": true, "frame": "#1a1b1d", "accent_on": true, "accent": "#0c0c0d",
		"decal_on": true, "decal": "#5d6166", "fork_on": true, "fork": "#151618", "finish": 3}],
	["Ice", {"frame_on": true, "frame": "#eef0f2", "accent_on": true, "accent": "#151618",
		"decal_on": true, "decal": "#2a7de1", "fork_on": false, "finish": 1}],
	["Electric", {"frame_on": true, "frame": "#2a7de1", "accent_on": false,
		"decal_on": true, "decal": "#c6e43a", "fork_on": true, "fork": "#151618", "finish": 1}],
	["Lime", {"frame_on": true, "frame": "#9fcf2a", "accent_on": false,
		"decal_on": true, "decal": "#151618", "fork_on": true, "fork": "#151618", "finish": 2}],
	["Gold Rush", {"frame_on": true, "frame": "#c9973a", "accent_on": false,
		"decal_on": true, "decal": "#151618", "fork_on": false, "finish": 1}],
	["Purple Haze", {"frame_on": true, "frame": "#6a35b8", "accent_on": true, "accent": "#1d1530",
		"decal_on": true, "decal": "#e0559b", "fork_on": true, "fork": "#f2f2ef", "finish": 2}],
	["Orange Crush", {"frame_on": true, "frame": "#f06a1d", "accent_on": false,
		"decal_on": true, "decal": "#f2f2ef", "fork_on": true, "fork": "#151618", "finish": 1}],
	# earned (Progress.UNLOCKS); kept at the end so saved paint numbers stay put
	["Night Shift", {"frame_on": true, "frame": "#0e0f11", "accent_on": true, "accent": "#0e0f11",
		"decal_on": true, "decal": "#39ff6a", "fork_on": true, "fork": "#0e0f11", "finish": 3}],
	["Copper", {"frame_on": true, "frame": "#b06a3b", "accent_on": true, "accent": "#3a2a1c",
		"decal_on": true, "decal": "#f2f2ef", "fork_on": true, "fork": "#151618", "finish": 1}],
	["Aurora", {"frame_on": true, "frame": "#1fb5a5", "accent_on": true, "accent": "#6a35b8",
		"decal_on": true, "decal": "#f2f2ef", "fork_on": true, "fork": "#141a2e", "finish": 1}],
	["Legend", {"frame_on": true, "frame": "#151618", "accent_on": true, "accent": "#d4743c",
		"decal_on": true, "decal": "#e6b84a", "fork_on": true, "fork": "#e6b84a", "finish": 1}],
	["Podium Gold", {"frame_on": true, "frame": "#e6b84a", "accent_on": true, "accent": "#f2f2ef",
		"decal_on": true, "decal": "#151618", "fork_on": true, "fork": "#f2f2ef", "finish": 1}],
]

const RIDER_KEYS := ["name", "top_style", "hoodie_model", "top_pattern", "top_a", "top_b", "top_c", "bottom_pattern", "bottom_a",
	"ora_frame", "ora_strap", "ora_logo", "ora_lens", "ora_tint",
	"poc_shell", "poc_visor", "poc_panel", "poc_logo", "poc_strap",
	"bottom_b", "bottom_c", "bottom_style", "armor", "armor_a", "armor_b", "gloves", "shoe_style", "boot_fit", "shoes", "shoe_trim", "soles", "helmet", "helmet_a", "helmet_b", "lens", "goggle", "goggles_on",
	"beanie_a", "beanie_b", "beanie_pattern", "beanie_cuff", "top_fit", "bottom_fit", "skin", "hair", "hair_style", "fh_shell_on", "fh_shell", "fh_accent_on", "fh_accent", "fh_clean", "fh_stickers", "fh_finish"]
const BIKE_KEYS := ["mx_number", "mx_graphic", "mx_tyre", "mx_exhaust", "frame_on", "frame", "accent_on", "accent", "decal_on", "decal", "fork_on", "fork", "finish", "hub", "bike_model", "bike",
	"p_grips", "p_bar", "p_stem", "p_levers", "p_cables", "p_saddle", "p_seatpost", "p_tread", "p_sidewall",
	"p_rim", "p_spokes", "p_hub", "p_rotor", "p_caliper", "p_cranks", "p_chainring", "p_chain", "p_cassette",
	"p_mech", "p_pedals", "p_lowers", "p_crown", "p_stanchion", "p_spring", "p_shock"]
## Garage > Bike > Bike: the bikes are BikeCatalog's (names(), index_for_look()). bike.gd
## (set_model) rides the one look["bike"] names; older clients read only look["bike_model"]
## (the list position) and show a V10 for one they don't have.


## Pick a bike for a look: keeps the id and the list position in step.
static func set_bike(look: Dictionary, i: int) -> void:
	i = clampi(i, 0, BikeCatalog.count() - 1)
	look["bike_model"] = i
	look["bike"] = BikeCatalog.id_of(i)


## The bike a look puts you on here (BikeCatalog position). The story is a bicycle's, and so are the
## tutorial's lessons (pedalling, manuals, crankflips): a bike with "story": false stays at home and you ride the downhill bike. The look itself isn't touched, so
## your own bike is back when you leave.
static func bike_for(look: Dictionary) -> int:
	var i := BikeCatalog.index_for_look(look)
	if not anywhere and (Terrain.career_map != "" or Projects.on_tutorial()) and not bool(BikeCatalog.at(i).get("story", true)):
		return BikeCatalog.index_of("v10", 0)
	return i

## Settings > Misc > Bike picked a bike that stays at home in the story and the lessons: it's ridden there
## too, till the game's closed or home_bike() puts you back.
static var anywhere := false


## Settings > Misc > Bike: change bikes on the spot, wherever you are and however fast you're going.
static func swap_bike(bike: Node, i: int) -> void:
	var look := get_look()
	set_bike(look, i)
	anywhere = not bool(BikeCatalog.at(i).get("story", true))
	save()
	var b := bike as Bike
	var was := _stands(b)
	apply_bike(b, look)
	# each sits at its own height: left at the last one's (or deep in the last one's travel, landing),
	# the new springs threw it in the air
	if b.grounded[0] and b.grounded[1]:
		var mid: Vector3 = (b.contact_position[0] + b.contact_position[1]) * 0.5
		b.global_position += b.avg_normal * (_stands(b) - (b.global_position - mid).dot(b.avg_normal))
		b.reset_physics_interpolation()
	elif b.grounded[0] or b.grounded[1]:
		b.global_position += b.avg_normal * (_stands(b) - was)
		b.reset_physics_interpolation()


## How high a bike's middle is over the ground, standing on its wheels with you on it.
static func _stands(b: Bike) -> float:
	return b.wheel_r + b.susp_down - (b.susp_sag(0) + b.susp_sag(1)) * 0.5


## The story's repair stand, its parts and your pack are for the bike the story's about: back on it.
static func home_bike(bike: Node) -> void:
	if Terrain.career_map != "" and not (bike.moto as Dictionary).is_empty():
		anywhere = false
		apply_bike(bike, get_look())
		if bike.damage:
			bike.damage.refit()


## Artwork sent to other riders: WebP, small enough for one multiplayer message.
const ART_NET_MAX := 60000          # base64 characters (the server takes 64 KB frames)

static var saves := 0        # goes up with every save (AccountSync: has the look changed?)
static var current := {}
static var art := {}        # layer -> Image (RGBA8)
static var art_tex := {}    # layer -> ImageTexture


## The saved look (loaded once), with defaults for anything missing.
static func get_look() -> Dictionary:
	if current.is_empty():
		current = DEFAULT.duplicate()
		var cf := ConfigFile.new()
		if RiderSkin.SewnPattern.has_saved(3):
			current.hoodie_model = HOODIE_LAB
		if cf.load(SAVE_PATH) == OK:
			for k: String in DEFAULT:
				current[k] = cf.get_value("look", k, current[k])
			if not cf.has_section_key("look", "boot_fit"):
				current["boot_fit"] = _boot_fit_was(current)
			if not cf.has_section_key("look", "motor_stock"):
				# saved before Dec 28, 2026, when stock was 60 hp and a 1.0 s slide: what was left at
				# stock follows it to 80 hp and 0.4 s, once. Anything you'd set yourself stays.
				if int(current["motor_hp"]) == 60:
					current["motor_hp"] = DEFAULT["motor_hp"]
				if int(current["motor_slide"]) == 100:
					current["motor_slide"] = DEFAULT["motor_slide"]
		_normalize_clothing(current)
		if int(current["helmet"]) == 1:
			current["helmet"] = 0
		# the bike: by id when saved with one (the list may have grown since), else by position
		set_bike(current, BikeCatalog.index_for_look(current) if cf.has_section_key("look", "bike") else int(current["bike_model"]))
		for layer: String in ART:
			var img := Image.load_from_file(ART[layer]["path"]) if FileAccess.file_exists(ART[layer]["path"]) else null
			set_art(layer, img)
		RiderSkin.style = geometry_style(current)
	return current


static func save() -> void:
	saves += 1
	var cf := ConfigFile.new()
	for k: String in current:
		cf.set_value("look", k, current[k])
	cf.save(SAVE_PATH)
	for layer: String in art:
		var img: Image = art[layer]
		if art_blank(layer):
			if FileAccess.file_exists(ART[layer]["path"]):
				DirAccess.remove_absolute(ART[layer]["path"])
		else:
			img.save_png(ART[layer]["path"])


## Replace an artwork layer (null = blank). Resized to the layer's size if needed.
static func set_art(layer: String, img: Image) -> void:
	var size: Vector2i = ART[layer]["size"]
	if img == null or img.is_empty():
		img = Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	else:
		img = img.duplicate()
		img.convert(Image.FORMAT_RGBA8)
		if img.get_size() != size:
			img.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
	art[layer] = img
	if art_tex.has(layer):
		(art_tex[layer] as ImageTexture).update(img)
	else:
		art_tex[layer] = ImageTexture.create_from_image(img)


static func art_blank(layer: String) -> bool:
	return not art.has(layer) or (art[layer] as Image).is_invisible()


## Push an edited layer to the GPU (call after painting into art[layer]).
static func art_changed(layer: String) -> void:
	(art_tex[layer] as ImageTexture).update(art[layer])
	art_material(layer).set_shader_parameter("has_art", not art_blank(layer))


## A layer's artwork for other riders: {"h": short hash, "d": base64 WebP}, {} if blank.
static func art_packet(layer: String) -> Dictionary:
	if art_blank(layer):
		return {}
	var img := (art[layer] as Image).duplicate() as Image
	# lower quality until it fits; very busy artwork goes at half size
	for half in [false, true]:
		if half:
			img.resize(maxi(1, img.get_width() / 2), maxi(1, img.get_height() / 2), Image.INTERPOLATE_BILINEAR)
		for q: float in [0.8, 0.6, 0.45]:
			var b64 := Marshalls.raw_to_base64(img.save_webp_to_buffer(true, q))
			if b64.length() <= ART_NET_MAX:
				return {"h": b64.sha256_text().left(16), "d": b64}
	return {}


## Decode art_packet()'s "d" into a texture (null if it isn't a valid picture).
static func art_from_packet(b64: String) -> ImageTexture:
	var img := Image.new()
	if b64.length() > ART_NET_MAX + 16 or img.load_webp_from_buffer(Marshalls.base64_to_raw(b64)) != OK:
		return null
	if img.get_width() > 1024 or img.get_height() > 1024:
		return null
	img.convert(Image.FORMAT_RGBA8)
	return ImageTexture.create_from_image(img)


static func art_material(layer: String) -> ShaderMaterial:
	return RiderSkin.helmet_material() if layer == "helmet" else RiderSkin.mat(layer) as ShaderMaterial


## One shareable outfit: {"name", "look": rider keys, "textures": {layer: PNG bytes}}
## (blank layers are left out).
static func export_outfit() -> Dictionary:
	var look := get_look()
	var rider := {}
	for k: String in RIDER_KEYS:
		rider[k] = look[k]
	var tex := {}
	for layer: String in ART:
		if not art_blank(layer):
			tex[layer] = (art[layer] as Image).save_png_to_buffer()
	return {"name": str(look.get("name", "My outfit")), "look": rider, "textures": tex}


## Wear an outfit from export_outfit() (e.g. downloaded): applies live and saves.
## Unknown keys are ignored; missing ones keep their current value.
static func import_outfit(d: Dictionary) -> void:
	var look := get_look()
	var src: Dictionary = d.get("look", {})
	for k: String in ["shoe_style", "shoe_trim"]:      # (an outfit from before there were shoes to pick)
		look[k] = DEFAULT[k]
	look["boot_fit"] = _boot_fit_was(src)
	_take(look, src, RIDER_KEYS)
	if d.has("name"):
		look["name"] = str(d["name"]).left(40)
	look["kit"] = -1
	_take_art(d.get("textures", {}))
	apply_rider(look)
	save()


## Copy the known keys out of a downloaded look, each only if it's the right kind of value.
static func _take(look: Dictionary, src: Dictionary, keys: Array) -> void:
	for k: String in keys:
		if not src.has(k):
			continue
		var v = src[k]
		if DEFAULT[k] is bool and v is bool:
			look[k] = v
		elif DEFAULT[k] is int and (v is int or v is float):
			look[k] = int(v)
		elif DEFAULT[k] is String and v is String and (k == "name" or DEFAULT[k] == "" and v == "" or Color.html_is_valid(v)):
			look[k] = (v as String).left(40)
	_normalize_clothing(look)


# Retired garment IDs in existing saves and shared outfits. Keep Cloth Lab at 2.
static func _normalize_clothing(look: Dictionary) -> void:
	if int(look.get("hoodie_model", 0)) == 1:
		look.hoodie_model = HOODIE_STANDARD
	if int(look.get("bottom_style", 0)) == 7:
		look.bottom_style = 6


static func _take_art(tex: Dictionary) -> void:
	for layer: String in ART:
		var img: Image = null
		var bytes = tex.get(layer)
		if bytes is PackedByteArray and not (bytes as PackedByteArray).is_empty():
			img = Image.new()
			if img.load_png_from_buffer(bytes) != OK:
				img = null
		set_art(layer, img)


## Everything in the Garage (rider, bike, setup, drawings) as one JSON-safe document for the account.
static func pack() -> Dictionary:
	var look := get_look()
	var out := {}
	for k: String in DEFAULT:
		out[k] = look[k]
	var tex := {}
	for layer: String in ART:
		if not art_blank(layer):
			tex[layer] = Marshalls.raw_to_base64((art[layer] as Image).save_png_to_buffer())
	return {"look": out, "textures": tex}


## Take a pack() over the current look (not applied or saved yet).
static func unpack(d: Dictionary) -> void:
	var look := get_look()
	var src: Variant = d.get("look", {})
	if src is Dictionary:
		_take(look, src, DEFAULT.keys())
	var tex := {}
	var b64: Variant = d.get("textures", {})
	if b64 is Dictionary:
		for layer: String in b64:
			tex[layer] = Marshalls.base64_to_raw(str(b64[layer]))
	_take_art(tex)


## A short text that changes with the look; "" when everything is stock. Only what differs from
## stock counts, so a new setting in an update doesn't look like the player changed something.
static func fingerprint() -> String:
	var look := get_look()
	var diff := {}
	for k: String in DEFAULT:
		if look[k] != DEFAULT[k]:
			diff[k] = look[k]
	for layer: String in ART:
		if not art_blank(layer):
			var c := HashingContext.new()
			c.start(HashingContext.HASH_MD5)
			c.update((art[layer] as Image).get_data())
			diff["art_" + layer] = c.finish().hex_encode()
	return "" if diff.is_empty() else JSON.stringify(diff).md5_text()


static func use_kit(look: Dictionary, index: int) -> void:
	look["kit"] = index
	for k: String in FH_KEYS + GEAR_KEYS:
		look[k] = DEFAULT[k]
	for k: String in KITS[index][1]:
		look[k] = KITS[index][1][k]


static func use_bike_kit(look: Dictionary, index: int) -> void:
	look["bike_kit"] = index
	for k: String in BikeParts.keys():
		look[k] = ""          # (a stock paint is the whole bike)
	for k: String in BIKE_KITS[index][1]:
		look[k] = BIKE_KITS[index][1][k]


static func col(look: Dictionary, key: String) -> Color:
	return Color.html(str(look.get(key, DEFAULT[key])))


## Push the look onto the shared rider materials (every rider updates), rebuilding the
## mesh only when the sleeves or helmet type changed.
## The geometry part of a look (sleeves, trousers cut, armour, helmet type) for RiderSkin.style.
static func geometry_style(look: Dictionary) -> Dictionary:
	var d := {}
	for k: String in GEOMETRY_KEYS:
		d[k] = int(look.get(k, DEFAULT[k]))
	_normalize_clothing(d)
	if not look.has("boot_fit"):
		d["boot_fit"] = _boot_fit_was(look)
	if d["helmet"] == 1:
		d["helmet"] = 0          # (the half shell is gone: old saves and other riders get the full face)
	return d


## An outfit from before you could choose (2026-12-23): jeans hung over the boots, everything else went in.
static func _boot_fit_was(look: Dictionary) -> int:
	return 1 if int(look.get("bottom_style", 0)) == RiderSkin.Garments.JEANS else 0


static func apply_rider(look: Dictionary) -> void:
	var want := geometry_style(look)
	if want != RiderSkin.style:
		RiderSkin.style = want
		RiderSkin.rebuild_all()
	apply_rider_to(look, func(key: String) -> Material:
		return RiderSkin.helmet_material() if key == "helmet_fh" else RiderSkin.mat(key), true)


## Paint a look onto a set of rider materials: the shared ones (the player) or another rider's
## own copies (RiderSkin.for_other_rider; `with_art` false: not the player's own drawings,
## but `other_art` {layer: ImageTexture}, the other rider's, received over the network).
static func apply_rider_to(look: Dictionary, mat: Callable, with_art: bool, other_art := {}) -> void:
	var tucked: bool = geometry_style(look)["boot_fit"] == 0
	for k: String in DEFAULT:
		if not look.has(k) or typeof(look[k]) != typeof(DEFAULT[k]) and not (DEFAULT[k] is int and look[k] is float):
			look = look.duplicate()
			look[k] = DEFAULT[k]
		elif DEFAULT[k] is String and k not in ["name", "bike"] and not k.begins_with("p_") and not Color.html_is_valid(str(look[k])):
			look = look.duplicate()
			look[k] = DEFAULT[k]
	var want := {"top_style": int(look["top_style"]), "helmet": int(look["helmet"])}
	var shirt := mat.call("shirt") as ShaderMaterial
	shirt.set_shader_parameter("pattern", int(look["top_pattern"]))
	shirt.set_shader_parameter("color_a", col(look, "top_a"))
	shirt.set_shader_parameter("color_b", col(look, "top_b"))
	shirt.set_shader_parameter("color_c", col(look, "top_c"))
	shirt.set_shader_parameter("cuff_y", TOP_CUFF[clampi(want["top_style"], 0, TOP_CUFF.size() - 1)])
	shirt.set_shader_parameter("roughness_value", 0.6 if want["top_style"] == 1 else 0.92)
	shirt.set_shader_parameter("top_long", want["top_style"] == 1)
	shirt.set_shader_parameter("anchored", RiderSkin.Garments.has_top(want["top_style"]))
	shirt.set_shader_parameter("fabric", TOP_FABRIC[clampi(want["top_style"], 0, TOP_FABRIC.size() - 1)])
	for layer: String in ART:
		var m := mat.call("helmet_fh" if layer == "helmet" else layer) as ShaderMaterial
		if m == null:
			continue
		var a: Dictionary = ART[layer]
		if not with_art:
			var t: Variant = other_art.get(layer)
			m.set_shader_parameter("has_art", t is ImageTexture)
			if t is ImageTexture:
				m.set_shader_parameter("art_tex", t)
				if not a.has("wrap"):
					m.set_shader_parameter("art_rect", Vector3(a["xr"], a["y0"], a["y1"]))
			continue
		if not art_tex.has(layer):
			set_art(layer, null)
		m.set_shader_parameter("art_tex", art_tex[layer])
		m.set_shader_parameter("has_art", not art_blank(layer))
		if not a.has("wrap"):
			m.set_shader_parameter("art_rect", Vector3(a["xr"], a["y0"], a["y1"]))
	var hm := mat.call("helmet_fh") as ShaderMaterial
	if hm == null:
		hm = ShaderMaterial.new()           # a half-shell rider has no full-face paint
	hm.set_shader_parameter("swap_shell", bool(look["fh_shell_on"]))
	hm.set_shader_parameter("shell", col(look, "fh_shell"))
	hm.set_shader_parameter("swap_accent", bool(look["fh_accent_on"]))
	hm.set_shader_parameter("accent", col(look, "fh_accent"))
	hm.set_shader_parameter("clean_mud", bool(look["fh_clean"]))
	hm.set_shader_parameter("hide_stickers", not bool(look["fh_stickers"]))
	hm.set_shader_parameter("finish", FINISH_ROUGH[clampi(int(look["fh_finish"]), 0, 3)])
	var knit := mat.call("beanie") as ShaderMaterial
	if knit:
		knit.set_shader_parameter("color_a", col(look, "beanie_a"))
		knit.set_shader_parameter("color_b", col(look, "beanie_b"))
		knit.set_shader_parameter("pattern", int(look["beanie_pattern"]))
	var pants := mat.call("pants") as ShaderMaterial
	pants.set_shader_parameter("pattern", int(look["bottom_pattern"]))
	pants.set_shader_parameter("color_a", col(look, "bottom_a"))
	pants.set_shader_parameter("color_b", col(look, "bottom_b"))
	pants.set_shader_parameter("color_c", col(look, "bottom_c"))
	var cut := clampi(int(look["bottom_style"]), 0, BOTTOM_FABRIC.size() - 1)
	pants.set_shader_parameter("fabric", BOTTOM_FABRIC[cut])
	pants.set_shader_parameter("anchored", RiderSkin.Garments.has_bottom(cut))
	pants.set_shader_parameter("give", BOTTOM_GIVE[cut])
	pants.set_shader_parameter("in_boots", int(look["shoe_style"]) == RiderSkin.Garments.BOOTS and tucked)
	for pair: Array in [["armor", "armor_a"], ["armor_b", "armor_b"], ["glove", "gloves"], ["shoe", "shoes"], ["shoe_trim", "shoe_trim"], ["shoe_lace", "shoe_trim"], ["sole", "soles"], ["skin", "skin"],
			["hair", "hair"], ["brow", "hair"], ["helmet", "helmet_a"], ["hstripe", "helmet_b"], ["stripe", "goggle"], ["lens", "lens"]]:
		var sm := mat.call(pair[0]) as StandardMaterial3D
		if sm:
			sm.albedo_color = col(look, pair[1])
		elif mat.call(pair[0]) is ShaderMaterial:      # gloves (garage_glove.gdshader)
			(mat.call(pair[0]) as ShaderMaterial).set_shader_parameter("albedo_color", col(look, pair[1]))
	var pad := mat.call("shoe_pad") as StandardMaterial3D        # the collar and heel: the shoe, a shade off
	if pad:
		var c := col(look, "shoes")
		pad.albedo_color = c.lightened(0.14) if c.get_luminance() < 0.5 else c.darkened(0.14)
	for key: String in ["shoe", "shoe_pad"]:
		var sm := mat.call(key) as StandardMaterial3D
		if sm:
			var kind := int(look["shoe_style"])
			sm.normal_enabled = kind == 1          # MTB shoes are woven (their model brings the UVs for it)
			sm.albedo_texture = preload("res://assets/garments/warp.png") if kind == 1 else null
			var shell := kind == RiderSkin.Garments.BOOTS and key == "shoe"
			sm.roughness = 0.45 if shell else 0.98
			sm.metallic_specular = 0.5 if shell else 0.02
	if int(look.helmet) == POC:
		for slot in ["poc_shell", "poc_visor", "poc_panel", "poc_logo", "poc_strap"]:
			var surface := mat.call(slot) as BaseMaterial3D
			if surface:
				surface.albedo_color = col(look,slot)
		for slot in ["ora_frame", "ora_strap", "ora_logo", "ora_lens"]:
			var ora_mat := mat.call(slot) as BaseMaterial3D
			if ora_mat:
				var paint := col(look,slot)
				if slot == "ora_lens":
					paint.a = clampf(float(look.ora_tint),10.0,100.0)/100.0
				ora_mat.albedo_color = paint
	var band := mat.call("gband") as ShaderMaterial
	if band:
		band.set_shader_parameter("albedo_color", col(look, "goggle"))


static func apply_bike(bike: Node, look: Dictionary) -> void:
	if bike and bike.has_method("set_model"):
		bike.set_model(bike_for(look))
	if bike and bike.has_method("apply_paint"):
		bike.apply_paint(look)
	if bike and bike.has_method("apply_suspension"):
		bike.apply_suspension(look)
	if bike and bike.has_method("apply_brakes"):
		bike.apply_brakes(look)
	if bike and bike.has_method("apply_motor"):
		bike.apply_motor(look)


static func apply_all(bike: Node) -> void:
	var look := get_look()
	apply_rider(look)
	apply_bike(bike, look)
