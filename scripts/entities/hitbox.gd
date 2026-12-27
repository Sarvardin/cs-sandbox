class_name Hitbox
extends Area3D
## Hitbox area that multiplies incoming damage and forwards it to the owning TargetBot.

signal hit_received(final_damage: int, is_headshot: bool)

@export var damage_multiplier: float = 1.0
@export var is_headshot: bool = false
@export var target_bot: Node


func receive_hit(base_damage: float, weapon: WeaponData = null, by_player: bool = true) -> int:
	var mult: float = 1.0 if (weapon != null and weapon.is_melee) else damage_multiplier
	var final_damage: float = base_damage * mult
	var owner_node := _resolve_owner()
	if owner_node != null:
		var dealt: int = owner_node.apply_damage(final_damage, is_headshot, weapon, by_player)
		if dealt > 0:
			hit_received.emit(dealt, is_headshot)
		return dealt
	return 0


func _resolve_owner() -> Node:
	if target_bot != null and target_bot.has_method("apply_damage"):
		return target_bot
	var p := get_parent()
	while p != null:
		if p.has_method("apply_damage"):
			return p
		p = p.get_parent()
	return null
