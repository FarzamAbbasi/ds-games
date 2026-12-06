## KayKit skeleton visual. The skeleton models ship without weapons, so this script attaches the
## separate weapon/shield models to the rig's hand-slot bones at runtime.
class_name SkeletonModel
extends CharacterModel

## Model held in the right hand (e.g. Skeleton_Blade.gltf).
@export var weapon_scene: PackedScene
## Model held in the left hand (e.g. Skeleton_Shield_Small_A.gltf). Optional.
@export var offhand_scene: PackedScene


func _ready() -> void:
	var skeleton := get_child(0).find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton:
		_attach(skeleton, "handslot.r", weapon_scene)
		_attach(skeleton, "handslot.l", offhand_scene)
	super()


func _attach(skeleton: Skeleton3D, bone: String, scene: PackedScene) -> void:
	if scene == null:
		return
	if skeleton.find_bone(bone) < 0:
		push_warning("SkeletonModel: bone %s not found" % bone)
		return
	var slot := BoneAttachment3D.new()
	slot.name = bone.replace(".", "_")
	slot.bone_name = bone
	skeleton.add_child(slot)
	slot.add_child(scene.instantiate())
