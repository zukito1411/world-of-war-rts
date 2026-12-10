extends Node2D

const Battle = preload("res://battle.gd")
const MAP: Texture2D = preload("res://assets/theater.png")
const PORTRAITS := {
	"core": preload("res://assets/core.png"),
	"foundry": preload("res://assets/foundry.png"),
	"engineer": preload("res://assets/engineer.png"),
	"rifle": preload("res://assets/rifle.png"),
	"ace": preload("res://assets/ace.png"),
}
const LIGHT = Color("#e0ecea")
const QUIET = Color("#a6bac2")
const MINT = Color("#73e0bf")
const AMBER = Color("#efc881")
const FOE = Color("#ff7768")

var game: Battle
var theater: Dictionary
var started := false
var setup: PanelContainer
var roster_panel: PanelContainer
var roster_title: Label
var roster_grid: GridContainer
var skills_panel: PanelContainer
var skill_body: VBoxContainer
var race_picker: OptionButton
var hero_picker: OptionButton
var enemy_picker: OptionButton
var difficulty_picker: OptionButton
var camera: Camera2D
var canvas: CanvasLayer
var hud: Control
var summary: Label
var selected_text: Label
var banner: Label
var toast: Label
var toast_end: float = 0.0
var minimap: TextureRect
var gear_panel: PanelContainer
var gear_buttons: Array[Button] = []
var selected: Array[Battle.Piece] = []
var building := ""
var mode := "advance"
var drag := false
var drag_delta: float = 0.0
var frame_time: float = 0.0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	theater = JSON.parse_string(FileAccess.get_file_as_string("res://assets/theater.json"))
	game = Battle.new(theater)
	game.notice.connect(show_notice)
	game.finished.connect(match_result)
	camera = Camera2D.new()
	camera.zoom = Vector2.ONE * 1.30
	camera.position = game.origin[0]
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = 3200
	camera.limit_bottom = 3200
	add_child(camera)
	camera.make_current()
	make_hud()
	make_match_setup()
	show_notice("Choose your faction, hero and opponent.")

func style(fill: String, line: String = "#2c474f") -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(fill)
	s.border_color = Color(line)
	s.set_border_width_all(1)
	s.set_corner_radius_all(8)
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func caption(text: String, size: int, color: Color = LIGHT) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size",size)
	label.add_theme_color_override("font_color",color)
	return label

func panel(bounds: Rect2, parent: Node = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = bounds.position
	p.size = bounds.size
	p.add_theme_stylebox_override("panel",style("#111c24e8"))
	(hud if parent == null else parent).add_child(p)
	return p

func action(text: String, callback: Callable, width: float = 85) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width,41)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size",15)
	b.add_theme_color_override("font_color",LIGHT)
	b.add_theme_color_override("font_hover_color",MINT)
	b.add_theme_stylebox_override("normal",style("#1a2b35"))
	b.add_theme_stylebox_override("hover",style("#27404a","#49706c"))
	b.add_theme_stylebox_override("pressed",style("#284c48","#79dfbd"))
	b.pressed.connect(callback)
	return b

func make_hud() -> void:
	canvas = CanvasLayer.new()
	add_child(canvas)
	hud = Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(hud)
	var header := panel(Rect2(14,12,1252,56))
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation",18)
	header.add_child(bar)
	var brand := caption("WORLD OF WAR",23)
	bar.add_child(brand)
	bar.add_child(caption("RTS  /  SKIRMISH",13,QUIET))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	summary = caption("",17,AMBER)
	bar.add_child(summary)

	var map_panel := panel(Rect2(1038,82,228,228))
	minimap = TextureRect.new()
	minimap.texture = MAP
	minimap.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	minimap.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	minimap.custom_minimum_size = Vector2(206,206)
	minimap.gui_input.connect(tap_map)
	minimap.draw.connect(draw_minimap)
	map_panel.add_child(minimap)

	banner = caption("",14,QUIET)
	banner.position = Vector2(20,84)
	hud.add_child(banner)

	var bottom := panel(Rect2(14,580,1252,125))
	var flow := VBoxContainer.new()
	flow.add_theme_constant_override("separation",6)
	bottom.add_child(flow)
	selected_text = caption("",16,QUIET)
	flow.add_child(selected_text)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation",7)
	flow.add_child(actions)
	actions.add_child(action("Select army",select_army,108))
	actions.add_child(action("Attack-move",func(): set_mode("advance"),110))
	actions.add_child(action("Move",func(): set_mode("move"),68))
	actions.add_child(action("Recruit worker",func(): recruit("engineer"),128))
	actions.add_child(action("Roster & tech",open_roster,126))
	actions.add_child(action("Hero skills",open_skills,112))
	actions.add_child(action("Rally workers",rally_workers,120))
	actions.add_child(action("Forge",open_forge,75))
	actions.add_child(action("Home",func(): camera.position=game.origin[0],70))
	toast = caption("",15,MINT)
	flow.add_child(toast)
	make_forge()
	make_roster()
	make_skills()

func rally_workers() -> void:
	if not started:
		return
	for u in game.owned(0,"engineer"):
		u.goal = "gather"
		u.mine = -1
	show_notice("Workers returned to gathering.")

func make_forge() -> void:
	gear_panel = panel(Rect2(380,167,520,0))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",6)
	gear_panel.add_child(layout)
	layout.add_child(caption("WAR FORGE",22))
	layout.add_child(caption("Bring a hero within range. Gear replaces their previous forge weapon.",14,QUIET))
	for i in Battle.FORGE.size():
		var row: Array = Battle.FORGE[i]
		var b := action("%s    %dg  ·  %d XP    +%d damage" % [row[0],row[1],row[2],row[3]],func(): buy_gear(i),380)
		layout.add_child(b)
		gear_buttons.append(b)
	layout.add_child(action("Close",func(): gear_panel.hide()))
	gear_panel.hide()

func open_forge() -> void:
	camera.position = game.forge
	gear_panel.show()

func buy_gear(i: int) -> void:
	var hero := current_hero()
	if hero != null and game.purchase(hero,i):
		gear_panel.hide()
	else:
		show_notice("Forge unlocks at 4:20. Bring an Ace with enough XP and gold.")

func select_army() -> void:
	building = ""
	selected.assign(game.force(0))

func set_mode(m: String) -> void:
	mode = m
	building = ""
	if selected.is_empty():
		select_army()
	show_notice("Tap the field to " + ("advance and engage." if m == "advance" else "move."))

func recruit(kind: String) -> void:
	if not started:
		return
	show_notice(("Queued " + str(game.data(game.faction(0).worker).name)) if game.train(0,kind) else "Check gold, lumber, supply, and the production queue.")

func show_notice(message: String) -> void:
	if toast != null:
		toast.text = message
	toast_end = game.time + 7.0

func match_result(winner: int) -> void:
	show_notice("Victory. The enemy has lost its final structure." if winner == 0 else "Defeat. Your final structure has fallen.")
	var dialog := panel(Rect2(406,240,468,165))
	var column := VBoxContainer.new()
	dialog.add_child(column)
	column.add_child(caption("VICTORY" if winner == 0 else "DEFEAT",30,AMBER))
	column.add_child(action("Start another skirmish",func(): get_tree().reload_current_scene(),280))

func tap_map(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		camera.position = (event.position / minimap.size).clamp(Vector2.ZERO,Vector2.ONE) * 3200
		minimap.accept_event()

func draw_minimap() -> void:
	if game == null:
		return
	var size := minimap.size
	for site in [[game.vault,FOE],[game.fountain,MINT],[game.forge,AMBER]]:
		minimap.draw_circle(site[0] / 3200.0 * size,5.0,Color("#101820"))
		minimap.draw_circle(site[0] / 3200.0 * size,3.3,site[1])
	for side in 2:
		for base in game.owned(side,"core"):
			var v: Vector2 = base.pos / 3200 * size
			minimap.draw_rect(Rect2(v-Vector2(3,3),Vector2(6,6)),MINT if side==0 else FOE)
	var view := get_viewport_rect().size / camera.zoom / 3200.0 * size
	minimap.draw_rect(Rect2(camera.get_screen_center_position()/3200.0*size-view/2,view),Color(0.8,0.93,0.97,0.6),false,1.0)

func field_click(p: Vector2) -> void:
	if game.ended or not started or roster_panel.visible or gear_panel.visible or skills_panel.visible:
		return
	if building != "":
		if game.build_entry(0,building,p):
			show_notice("Construction started")
			building = ""
		else:
			show_notice("Find clear ground near an engineer and away from enemies.")
		return
	var hit := game.find_close(p,0,25.0)
	if hit != null:
		selected.assign([hit])
		return
	if p.distance_to(game.forge) < 28:
		open_forge()
		return
	var target := game.find_close(p,0,25.0,true)
	var index := 0
	for u in selected:
		var spread := Vector2.RIGHT.rotated(index*2.399963)*minf(50,12*sqrt(index))
		if u.kind == "engineer":
			if not game.gather_at(u,p):
				game.order(u,p+spread,"move")
		elif target != null and mode == "advance":
			game.order(u,target.pos,"advance",target)
		else:
			game.order(u,p+spread,mode)
		index += 1

func _unhandled_input(event: InputEvent) -> void:
	if not started:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				drag = true
				drag_delta = 0.0
			else:
				if drag and drag_delta < 14:
					field_click(get_global_mouse_position())
				drag = false
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var z := clampf(camera.zoom.x + (0.14 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -0.14),0.8,2.2)
			camera.zoom = Vector2.ONE*z
		elif event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			field_click(get_global_mouse_position())
	elif event is InputEventMouseMotion and drag:
		drag_delta += event.relative.length()
		if drag_delta >= 14:
			camera.position = (camera.position-event.relative/camera.zoom).clamp(Vector2.ZERO,Vector2.ONE*3200)
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_Q: select_army()
			KEY_A: set_mode("advance")
			KEY_M: set_mode("move")
			KEY_ESCAPE:
				gear_panel.hide()
				roster_panel.hide()
				skills_panel.hide()
				building = ""

func _process(delta: float) -> void:
	frame_time = minf(frame_time + delta,0.3)
	while frame_time >= 0.05:
		if started:
			game.tick(0.05)
		frame_time -= 0.05
	selected.assign(selected.filter(func(u): return u.alive()))
	var seconds := int(game.time)
	var hero := current_hero()
	var food := game.supply(0)
	summary.text = "%d GOLD     %d WOOD     %d/%d FOOD     %02d:%02d" % [game.gold[0],game.lumber[0],food.x,food.y,seconds/60,seconds%60]
	banner.text = game.race_name(0)+" vs "+game.race_name(1)+"     ·     FOUNTAIN "+("TIER %d" % game.wave_level if game.wave_level>0 else "OPENS AT 2:20")
	selected_text.text = "%s   /   %s%s" % [(selected[0].title if selected.size()==1 else "%d selected" % selected.size()) if not selected.is_empty() else "Tap a unit or select army", mode.capitalize() if building=="" else "Place "+str(game.data(building).get("name",building)), ("   ·   %s  %d XP" % [hero.title,hero.xp]) if hero!=null else ""]
	if toast_end < game.time:
		toast.text = ""
	if gear_panel.visible:
		for i in gear_buttons.size():
			var item: Array = Battle.FORGE[i]
			gear_buttons[i].disabled = hero==null or game.time<260 or hero.xp<item[2] or game.gold[0]<item[1] or hero.perk>=i or hero.pos.distance_to(game.forge)>80
	minimap.queue_redraw()
	queue_redraw()

func site_marker(p: Vector2, label: String, color: Color, radius: float) -> void:
	draw_circle(p,radius,Color(color,0.14))
	draw_arc(p,radius,0,TAU,34,Color(color,0.65),1.5,true)
	draw_string(ThemeDB.fallback_font,p+Vector2(-radius,-radius-9),label,HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)

func _draw() -> void:
	if game == null:
		return
	draw_texture_rect(MAP,Rect2(0,0,3200,3200),false)
	var center := camera.get_screen_center_position() if camera else Vector2.ZERO
	for mine in game.mines:
		var p: Vector2 = mine.pos
		if p.distance_squared_to(center)>800000:
			continue
		draw_colored_polygon(PackedVector2Array([p+Vector2(-19,0),p+Vector2(-4,-18),p+Vector2(15,-12),p+Vector2(19,8),p+Vector2(-12,12)]),Color("#3f4949"))
		draw_circle(p-Vector2(1,3),7,AMBER.darkened(0.18))
		draw_arc(p,22,0,TAU,20,Color(AMBER,0.38),1,true)
		if mine.gold<=0:
			draw_line(p-Vector2(10,10),p+Vector2(10,10),FOE,2)
	for timber in game.woods:
		var p: Vector2 = timber.pos
		if timber.wood > 0 and p.distance_squared_to(center)<550000:
			draw_colored_polygon(PackedVector2Array([p+Vector2(-9,8),p+Vector2(0,-12),p+Vector2(9,8)]),Color("#405c43"))
			draw_line(p+Vector2(0,-8),p+Vector2(0,11),Color("#88ab64"),1.3,true)
	site_marker(game.forge,"WAR FORGE",AMBER,34)
	site_marker(game.fountain,"FOUNTAIN OF TRIALS",MINT,47)
	site_marker(game.vault,"IRON VAULT",FOE,66)
	if game.rapier.is_finite():
		site_marker(game.rapier,"DIVINE RAPIER  ·  %ds" % maxi(0,int(ceil(game.rapier_expiry-game.time))),AMBER,24)
	for u in game.units:
		if not u.alive() or u.pos.distance_squared_to(center)>900000:
			continue
		var color := game.faction_color(u.side) if u.side < 2 else AMBER
		var p: Vector2 = u.pos
		var r: float = u.radius
		draw_set_transform(p)
		draw_circle(Vector2(2,5),r+1,Color(0.03,0.07,0.09,0.65))
		if PORTRAITS.has(u.art):
			var icon: Texture2D = PORTRAITS[u.art]
			draw_texture_rect(icon,Rect2(Vector2(-r,-r)*0.92,Vector2.ONE*r*1.84),false,Color.WHITE.lerp(color,0.20))
			draw_arc(Vector2.ZERO,r,0,TAU,28,color,1.8,true)
		elif u.side < 2:
			draw_emblem(u,color)
		else:
			draw_circle(Vector2.ZERO,r-2,color.darkened(0.56))
			draw_arc(Vector2.ZERO,r,0,TAU,16,color,2,true)
			draw_line(Vector2.ZERO,u.orient.normalized()*r*0.7,color,3)
		if u == game.carrier:
			draw_arc(Vector2.ZERO,r+6,0,TAU,30,AMBER,2.5,true)
		if selected.has(u):
			draw_arc(Vector2.ZERO,r+5,0,TAU,24,Color.WHITE,1.6,true)
		if u.hp<u.max_hp or selected.has(u):
			draw_rect(Rect2(-r,-r-8,r*2,4),Color("#121c23"))
			draw_rect(Rect2(-r,-r-8,r*2*clampf(u.hp/u.max_hp,0,1),3),color)
		if u.firing>0:
			draw_line(Vector2.ZERO,u.shot-p,Color(color, u.firing/0.19),2.0,true)
		draw_set_transform(Vector2.ZERO)

func make_match_setup() -> void:
	setup = panel(Rect2(393,152,494,0))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation",11)
	setup.add_child(content)
	content.add_child(caption("CHOOSE YOUR FACTION",24))
	content.add_child(caption("Your faction",14,QUIET))
	race_picker = OptionButton.new()
	content.add_child(race_picker)
	content.add_child(caption("Starting hero",14,QUIET))
	hero_picker = OptionButton.new()
	content.add_child(hero_picker)
	content.add_child(caption("Enemy faction",14,QUIET))
	enemy_picker = OptionButton.new()
	content.add_child(enemy_picker)
	content.add_child(caption("Enemy difficulty",14,QUIET))
	difficulty_picker = OptionButton.new()
	content.add_child(difficulty_picker)
	for label in ["Normal","Hard","Insane"]:
		difficulty_picker.add_item(label)
	difficulty_picker.select(2)
	for f in game.roster.factions:
		race_picker.add_item(f.name,f.id)
		enemy_picker.add_item(f.name,f.id)
	race_picker.select(8)
	enemy_picker.select(3)
	race_picker.item_selected.connect(refresh_heroes)
	refresh_heroes(8)
	content.add_child(action("Start skirmish",start_match,292))

func refresh_heroes(index: int) -> void:
	hero_picker.clear()
	for raw in game.roster.factions[race_picker.get_item_id(index)].heroes:
		hero_picker.add_item(game.data(raw).name)

func start_match() -> void:
	var player := race_picker.get_selected_id()
	var opponent := enemy_picker.get_selected_id()
	var hero: String = game.roster.factions[player].heroes[hero_picker.selected]
	game = Battle.new(theater,player,opponent,difficulty_picker.selected,hero)
	game.notice.connect(show_notice)
	game.finished.connect(match_result)
	camera.position = game.origin[0]
	selected.clear()
	setup.hide()
	started = true
	show_notice("Open the roster to train, build, and upgrade.")
	queue_redraw()

func make_roster() -> void:
	roster_panel = panel(Rect2(255,103,770,445))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",8)
	roster_panel.add_child(layout)
	var heading := HBoxContainer.new()
	layout.add_child(heading)
	roster_title = caption("",23)
	roster_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(roster_title)
	heading.add_child(action("Close",func(): roster_panel.hide()))
	var bar := HBoxContainer.new()
	layout.add_child(bar)
	for i in ["Army","Heroes","Buildings","Upgrades"]:
		bar.add_child(action(i,func(): populate_roster(i),112))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = 316
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layout.add_child(scroll)
	roster_grid = GridContainer.new()
	roster_grid.columns = 2
	roster_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_grid.add_theme_constant_override("h_separation",6)
	roster_grid.add_theme_constant_override("v_separation",5)
	scroll.add_child(roster_grid)
	roster_panel.hide()

func open_roster() -> void:
	if not started:
		return
	populate_roster("Army")
	roster_panel.show()

func populate_roster(page: String) -> void:
	var f := game.faction(0)
	roster_title.text = f.name + "  /  " + page
	for item in roster_grid.get_children():
		roster_grid.remove_child(item)
		item.queue_free()
	var codes: Array = []
	match page:
		"Army": codes = [f.worker]+f.units
		"Heroes": codes = f.heroes
		"Buildings": codes = [f.core] + f.buildings
		"Upgrades":
			codes = f.tier.slice(1)
			for id in f.buildings:
				for upgrade in game.data(id).upgrades:
					if upgrade not in codes:
						codes.append(upgrade)
	for id in codes:
		var info := game.data(id)
		var name: String = info.name
		var stat := "%dg" % info.gold
		if int(info.wood)>0:
			stat += "  %dw" % info.wood
		var b := action("%s   ·   %s" % [name,stat],func(): roster_action(id,page),355)
		b.add_theme_font_size_override("font_size",14)
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var needs: Array[String] = []
		for req in info.requires:
			needs.append(game.data(req).get("name",req))
		if not needs.is_empty():
			b.tooltip_text = "Requires " + ", ".join(needs)
		elif not info.producer.is_empty() and page in ["Army","Heroes"]:
			var provider := game.data(info.producer[0])
			b.tooltip_text = "Trained at the " + provider.get("name",info.producer[0])
		roster_grid.add_child(b)

func roster_action(code: String, page: String) -> void:
	var info := game.data(code)
	if page == "Buildings":
		if code not in game.data(game.faction(0).worker).builds:
			show_notice(info.name+" is created by upgrading its earlier building.")
			return
		building = code
		roster_panel.hide()
		show_notice("Place " + info.name + " near a worker.")
		return
	if page == "Upgrades":
		for base in game.units:
			if base.alive() and base.side==0 and base.structure() and game.upgrade_entry(base,code):
				show_notice("Upgrading to " + info.name)
				roster_panel.hide()
				return
	elif game.train_entry(0,code):
		show_notice("Training " + info.name)
		roster_panel.hide()
		return
	var ready: Array[String] = []
	for dependency in info.requires:
		if not game.owns_code(0,dependency):
			ready.append(game.data(dependency).get("name",dependency))
	if not ready.is_empty():
		show_notice("Requires " + ", ".join(ready))
	elif not info.producer.is_empty() and page!="Upgrades":
		show_notice("Check resources, supply, and the " + game.data(info.producer[0]).get("name","producer") + " queue.")
	else:
		show_notice("Check resources, hero slots, and building requirements.")
	roster_panel.hide()

func current_hero() -> Battle.Piece:
	for u in selected:
		if u.alive() and u.kind=="ace":
			return u
	var heroes := game.owned(0,"ace")
	return heroes[0] if not heroes.is_empty() else null

func make_skills() -> void:
	skills_panel = panel(Rect2(393,188,494,0))
	skill_body = VBoxContainer.new()
	skill_body.add_theme_constant_override("separation",7)
	skills_panel.add_child(skill_body)
	skills_panel.hide()

func open_skills() -> void:
	var hero := current_hero()
	if hero == null:
		show_notice("Recruit a hero first.")
		return
	for child in skill_body.get_children():
		skill_body.remove_child(child)
		child.queue_free()
	var lvl := mini(10,1+int(hero.xp/150))
	skill_body.add_child(caption(hero.title+"  /  Level %d" % lvl,20))
	for i in mini(4,hero.skills.size()):
		var kind: Array = hero.skills[i]
		var label := "%s  ·  %s  ·  Lv %d" % [kind[0],kind[1].capitalize(),6 if i==3 else i+1]
		var b := action(label,func(): cast_selected(hero,i))
		b.disabled = lvl<(6 if i==3 else i+1) or hero.skill_ready[i]>game.time
		skill_body.add_child(b)
	skill_body.add_child(action("Close",func(): skills_panel.hide()))
	skills_panel.show()

func cast_selected(hero: Battle.Piece, i: int) -> void:
	if game.hero_skill(hero,i):
		skills_panel.hide()
	else:
		show_notice("This skill needs an enemy within range or has a cooldown.")
		skills_panel.hide()

func draw_emblem(u: Battle.Piece, pigment: Color) -> void:
	var r := u.radius*.78
	if u.structure():
		var n := 4+(game.races[u.side]%3)
		var stone := PackedVector2Array()
		for i in n:
			stone.append(Vector2.UP.rotated(TAU*float(i)/n+PI/4.)*r)
		draw_colored_polygon(stone,pigment.darkened(.65))
		draw_polyline(PackedVector2Array(Array(stone)+[stone[0]]),pigment,2.0,true)
		draw_rect(Rect2(-r*.34,-r*.34,r*.68,r*.68),pigment.darkened(.2))
		return
	match u.flavor:
		"siege":
			draw_rect(Rect2(-r,-r*.62,r*2,r*1.24),pigment.darkened(.32))
			draw_line(Vector2.ZERO,u.orient*r*1.25,Color("#c2a88e"),3.5,true)
		"air":
			draw_colored_polygon(PackedVector2Array([Vector2(-r,4),Vector2(0,-r),Vector2(r,4),Vector2(0,1)]),pigment)
		"support":
			draw_circle(Vector2.ZERO,r*.72,pigment.darkened(.48))
			draw_line(Vector2(-r*.55,0),Vector2(r*.55,0),pigment,2.4,true)
			draw_line(Vector2(0,-r*.55),Vector2(0,r*.55),pigment,2.4,true)
		_:
			var shape := PackedVector2Array([Vector2(-r,0),Vector2(-r*.52,-r*.75),Vector2(r*.52,-r*.75),Vector2(r,0),Vector2(r*.5,r*.74),Vector2(-r*.5,r*.74)])
			draw_colored_polygon(shape,pigment.darkened(.36 if u.kind=="ace" else .49))
			draw_line(Vector2(0,-r*.7),Vector2(0,r*.62),pigment,2.1,true)
			draw_line(Vector2.ZERO,u.orient*r,pigment,2.4,true)
