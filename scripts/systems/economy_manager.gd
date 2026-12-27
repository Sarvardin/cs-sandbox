class_name EconomyManager
extends Node
## Manages player money, Sandbox ($16000) vs Pistol ($800) economy modes,
## Kevlar + Helmet armor mitigation, and kill rewards.

signal money_changed(amount: int)
signal money_rewarded(amount: int)
signal armor_changed(armor_value: int, has_helmet: bool)
signal economy_mode_changed(is_sandbox: bool)

@export var sandbox_start_money: int = 16000
@export var pistol_start_money: int = 800
@export var max_money: int = 16000
@export var kevlar_price: int = 650
@export var kevlar_helmet_price: int = 1000

var money: int = 16000
var armor: int = 0
var has_helmet: bool = false
var is_sandbox_mode: bool = true


func _ready() -> void:
	money = sandbox_start_money if is_sandbox_mode else pistol_start_money
	money_changed.emit(money)
	armor_changed.emit(armor, has_helmet)


func can_afford(cost: int) -> bool:
	return money >= cost


func spend(cost: int) -> bool:
	if cost <= 0:
		return true
	if money < cost:
		return false
	money -= cost
	money_changed.emit(money)
	return true


func add_money(amount: int) -> void:
	if amount <= 0:
		return
	money = mini(money + amount, max_money)
	money_changed.emit(money)


func toggle_economy_mode() -> bool:
	is_sandbox_mode = not is_sandbox_mode
	money = sandbox_start_money if is_sandbox_mode else pistol_start_money
	money_changed.emit(money)
	economy_mode_changed.emit(is_sandbox_mode)
	return is_sandbox_mode


func reset_for_new_match() -> void:
	money = sandbox_start_money if is_sandbox_mode else pistol_start_money
	armor = 0
	has_helmet = false
	money_changed.emit(money)
	armor_changed.emit(armor, has_helmet)


func buy_kevlar() -> bool:
	if armor >= 100:
		return false
	if not spend(kevlar_price):
		return false
	armor = 100
	armor_changed.emit(armor, has_helmet)
	return true


func buy_kevlar_helmet() -> bool:
	if armor >= 100 and has_helmet:
		return false
	var cost: int = 350 if armor >= 100 else kevlar_helmet_price
	if not spend(cost):
		return false
	armor = 100
	has_helmet = true
	armor_changed.emit(armor, has_helmet)
	return true


func award_kill(weapon: WeaponData) -> int:
	var reward: int = weapon.kill_reward if weapon != null else 300
	add_money(reward)
	money_rewarded.emit(reward)
	return reward


func mitigate_damage(raw_damage: float, is_headshot: bool, armor_penetration: float = 0.72) -> int:
	if raw_damage <= 0.0:
		return 0
	if armor <= 0 or (is_headshot and not has_helmet):
		return maxi(roundi(raw_damage), 1)

	var pass_ratio: float = clampf(0.48 + 0.52 * armor_penetration, 0.52, 0.98)
	var final_hp_dmg: int = maxi(roundi(raw_damage * pass_ratio), 1)
	var absorbed: float = maxf(raw_damage - float(final_hp_dmg), 1.0)
	var armor_loss: int = maxi(roundi(absorbed * 0.75), 1)

	armor = maxi(armor - armor_loss, 0)
	if armor <= 0:
		has_helmet = false
	armor_changed.emit(armor, has_helmet)
	return final_hp_dmg
