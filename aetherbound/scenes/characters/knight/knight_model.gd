## Visual-only knight: shows/hides gear meshes (customization, later equipment) and plays animations.
## Shared by the player and the main-menu preview. Animation helpers come from CharacterModel.
class_name KnightModel
extends CharacterModel

const SHIELDS := {
	"none": "",
	"round": "Round_Shield",
	"badge": "Badge_Shield",
	"rectangle": "Rectangle_Shield",
	"spike": "Spike_Shield",
}
const WEAPONS := {
	"1h_sword": "1H_Sword",
	"2h_sword": "2H_Sword",
}

var _gear := {}          # mesh name -> MeshInstance3D


func _ready() -> void:
	super()
	for mesh_name in ["1H_Sword_Offhand", "Badge_Shield", "Rectangle_Shield", "Round_Shield", "Spike_Shield",
			"1H_Sword", "2H_Sword", "Knight_Helmet", "Knight_Cape"]:
		var mi := _source.find_child(mesh_name, true, false) as MeshInstance3D
		if mi:
			_gear[mesh_name] = mi
		else:
			push_warning("KnightModel: mesh %s not found in model" % mesh_name)
	apply_options(GameState.appearance)


## options: {"helmet": bool, "cape": bool, "shield": key of SHIELDS, "weapon": key of WEAPONS}
func apply_options(options: Dictionary) -> void:
	_set_visible("Knight_Helmet", bool(options.get("helmet", true)))
	_set_visible("Knight_Cape", bool(options.get("cape", true)))
	_set_visible("1H_Sword_Offhand", false)
	var weapon: String = options.get("weapon", "1h_sword")
	for key in WEAPONS:
		_set_visible(WEAPONS[key], key == weapon)
	# A two-handed sword needs both hands, so it hides the shield.
	var shield: String = "none" if weapon == "2h_sword" else options.get("shield", "round")
	for key in SHIELDS:
		if SHIELDS[key] != "":
			_set_visible(SHIELDS[key], key == shield)


## Tint the weapons with a soft glow in `colour` (rarity colour); alpha 0 removes it.
func set_weapon_glow(colour: Color) -> void:
	var mat: StandardMaterial3D = null
	if colour.a > 0.0:
		mat = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		mat.albedo_color = Color(colour, 0.45)
	for weapon in WEAPONS.values():
		if _gear.has(weapon):
			set_base_overlay(_gear[weapon], mat)


func _set_visible(mesh_name: String, on: bool) -> void:
	if _gear.has(mesh_name):
		(_gear[mesh_name] as Node3D).visible = on
