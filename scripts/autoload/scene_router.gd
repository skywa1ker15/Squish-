extends Node
## Autoload "Router" — STUB (owner: meta agent). Screen navigation with an animated goo-wipe transition.
## Screens are plain scripts instantiated with .new(); if the screen has setup(params) it is called before add_child.
## Registry:
##   "menu"       res://scripts/ui/main_menu.gd           (Control)
##   "game"       res://scripts/game/game.gd              (Node2D)  params {"mode": "endless"|"daily"}
##   "collection" res://scripts/ui/collection_screen.gd   (Control) skins / eyes / trails / effects
##   "themes"     res://scripts/ui/themes_screen.gd       (Control)
##   "missions"   res://scripts/ui/missions_screen.gd     (Control) missions + achievements
##   "stats"      res://scripts/ui/stats_screen.gd        (Control)
##   "settings"   res://scripts/ui/settings_screen.gd     (Control)
##   "daily"      res://scripts/ui/daily_screen.gd        (Control) daily challenge + 7-day reward calendar
## Android back: Router forwards to current screen's `on_back() -> bool` (true = handled), else goes to "menu".

signal screen_changed(name: String)

var current_name := ""
var current_params: Dictionary = {}
var current: Node = null


func goto(screen: String, params: Dictionary = {}) -> void:
	current_name = screen
	current_params = params
	screen_changed.emit(screen)


func back() -> void:
	goto("menu")
