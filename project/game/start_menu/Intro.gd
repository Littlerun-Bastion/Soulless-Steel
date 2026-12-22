extends Control

@onready var Logo = $Logo

func _ready():
	FileManager.load_game()
	
	AudioManager.play_sfx("startup")
	Logo.modulate.a = 0.0
	
	await get_tree().create_timer(.5).timeout
	
	var tween = create_tween()
	tween.tween_property(Logo, "modulate:a", 1.0, .3)
	
	await tween.finished
	await get_tree().create_timer(2.0).timeout
	
	TransitionManager.transition_to(first_scene(), boot_command())


## Where the game goes from the logo: straight into the hub (Home), with no
## menu in between. A profile that has not done the onboarding gets that
## first. With no profile loaded, the pilot profiles page comes first, to
## pick or make one. The first-boot tutorial planned to replace it is chosen
## here too.
static func first_scene() -> String:
	if not FileManager.profile_loaded:
		return Profiles.SCENE_PATH
	return Onboarding.SCENE_PATH if Onboarding.is_due() else Home.SCENE_PATH


## What MechOS types on the way to first_scene(). Nothing before the
## onboarding: its SAV is dead.
static func boot_command() -> String:
	return "" if first_scene() == Onboarding.SCENE_PATH else "boot"
