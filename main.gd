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
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/theater.json"))
	game = Battle.new(data)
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
	show_notice("Select your army, then tap terrain to issue an order.")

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
	actions.add_child(action("Engineer · 80",func(): recruit("engineer"),115))
	actions.add_child(action("Rifle · 115",func(): recruit("rifle"),95))
	actions.add_child(action("Ace · 265",func(): recruit("ace"),92))
	actions.add_child(action("Foundry · 220",func(): set_build("foundry"),110))
	actions.add_child(action("Core · 460",func(): set_build("core"),95))
	actions.add_child(action("Forge",open_forge,75))
	actions.add_child(action("Home",func(): camera.position=game.origin[0],70))
	toast = caption("",15,MINT)
	flow.add_child(toast)
	make_forge()

func make_forge() -> void:
	gear_panel = panel(Rect2(380,167,520,0))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation",6)
	gear_panel.add_child(layout)
	layout.add_child(caption("WAR FORGE",22))
	layout.add_child(caption("Bring your Ace within range. Gear replaces its previous forge weapon.",14,QUIET))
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
	var heroes := game.owned(0,"ace")
	if not heroes.is_empty() and game.purchase(heroes[0],i):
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

func set_build(kind: String) -> void:
	building = kind
	show_notice("Tap open ground within an engineer's reach.")

func recruit(kind: String) -> void:
	show_notice(("Deployed " + kind) if game.train(0,kind) else "Need gold and a ready production building.")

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
	if game.ended:
		return
	if building != "":
		if game.build(0,building,p):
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
			var mine := game.available_mine(p,0)
			if mine >= 0 and p.distance_to(game.mines[mine].pos) <= 46:
				u.mine = mine
				game.order(u,game.mines[mine].pos,"gather")
			else:
				game.order(u,p+spread,"move")
		elif target != null and mode == "advance":
			game.order(u,target.pos,"advance",target)
		else:
			game.order(u,p+spread,mode)
		index += 1

func _unhandled_input(event: InputEvent) -> void:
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
				building = ""

func _process(delta: float) -> void:
	frame_time = minf(frame_time + delta,0.3)
	while frame_time >= 0.05:
		game.tick(0.05)
		frame_time -= 0.05
	selected.assign(selected.filter(func(u): return u.alive()))
	var seconds := int(game.time)
	var hero: Array[Battle.Piece] = game.owned(0,"ace")
	summary.text = "%d GOLD     %d TROOPS     %02d:%02d" % [game.gold[0],game.force(0).size(),seconds/60,seconds%60]
	banner.text = "IRON VAULT" + ("  ·  WARD ACTIVE" if game.ward_active() else "  ·  RAPIER LOOSE" if game.rapier.is_finite() else "") 
	banner.text = banner.text + ("      FOUNTAIN  ·  TIER %d" % game.wave_level if game.wave_level>0 else "      FOUNTAIN OPENS AT 2:20")
	selected_text.text = "%s   /   %s%s" % [("%d selected" % selected.size()) if not selected.is_empty() else "Tap a unit or select army", mode.capitalize() if building=="" else "Place "+building, ("   ·   Ace %d XP" % hero[0].xp) if not hero.is_empty() else ""]
	if toast_end < game.time:
		toast.text = ""
	if gear_panel.visible:
		for i in gear_buttons.size():
			var item: Array = Battle.FORGE[i]
			gear_buttons[i].disabled = hero.is_empty() or game.time<260 or hero[0].xp<item[2] or game.gold[0]<item[1] or hero[0].perk>=i or hero[0].pos.distance_to(game.forge)>80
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
	site_marker(game.forge,"WAR FORGE",AMBER,34)
	site_marker(game.fountain,"FOUNTAIN OF TRIALS",MINT,47)
	site_marker(game.vault,"IRON VAULT",FOE,66)
	if game.rapier.is_finite():
		site_marker(game.rapier,"DIVINE RAPIER  ·  %ds" % maxi(0,int(ceil(game.rapier_expiry-game.time))),AMBER,24)
	for u in game.units:
		if not u.alive() or u.pos.distance_squared_to(center)>900000:
			continue
		var color := MINT if u.side==0 else FOE if u.side==1 else AMBER
		var p: Vector2 = u.pos
		var r: float = u.radius
		draw_set_transform(p)
		draw_circle(Vector2(2,5),r+1,Color(0.03,0.07,0.09,0.65))
		if PORTRAITS.has(u.kind):
			var icon: Texture2D = PORTRAITS[u.kind]
			draw_texture_rect(icon,Rect2(Vector2(-r,-r)*0.92,Vector2.ONE*r*1.84),false,Color.WHITE.lerp(color,0.20))
			draw_arc(Vector2.ZERO,r,0,TAU,28,color,1.8,true)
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
