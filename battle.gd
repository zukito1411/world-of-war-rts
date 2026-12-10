extends RefCounted

signal notice(message: String)
signal finished(winner: int)

const HP := {"core": 1500, "foundry": 710, "engineer": 110, "rifle": 230, "ace": 680,
	"wave": 145, "golem": 2200, "boss": 7300}
const FORGE := [
	["Forged Edge", 850, 100, 24, 0, 0],
	["Bulwark Blade", 1450, 320, 39, 5, 0],
	["Bloodsteel Cleaver", 2200, 700, 64, 0, 250],
	["Sovereign Cutter", 2950, 1250, 88, 9, 0],
]
const NEUTRAL = 2

class Piece:
	var number: int
	var code := ""
	var title := ""
	var art := ""
	var flavor := ""
	var queue_code := ""
	var queue_upgrade := false
	var resource := "gold"
	var pending_resource := ""
	var pending_mine := -1
	var speed := 82.0
	var rate := 1.13
	var airborne := false
	var anti_air := true
	var hit_ground := true
	var skills: Array = []
	var skill_ready: Array[float] = [0.0,0.0,0.0,0.0]
	var ward_until := 0.0
	var kind: String
	var side: int
	var pos: Vector2
	var hp: float
	var max_hp: float
	var ready: float = 0.0
	var building_until: float = 0.0
	var last_hit: float = -999.0
	var radius: float = 10.0
	var damage: float = 0.0
	var armor: float = 0.0
	var reach: float = 0.0
	var cooldown: float = 0.0
	var orient := Vector2.RIGHT
	var dest := Vector2.ZERO
	var path := PackedVector2Array()
	var waypoint: int = 0
	var goal := "idle"
	var focus: Piece
	var next_route: float = 0.0
	var mine: int = -1
	var cargo: int = 0
	var xp: int = 0
	var perk: int = -1
	var firing: float = 0.0
	var shot := Vector2.ZERO

	func structure() -> bool:
		return kind == "core" or kind == "foundry"

	func alive() -> bool:
		return hp > 0.0

var spec: Dictionary
var units: Array[Piece] = []
var gold: Array[int] = [500, 500]
var lumber: Array[int] = [150, 150]
var races: Array[int] = [8,3]
var roster: Dictionary
var difficulty := 1
var woods: Array[Dictionary] = []
var siege_until := 0.0
var relief_until := 0.0
var bot_blueprint := ""
var bot_builder: Piece
var bot_build_pos := Vector2.ZERO
var bot_build_until := 0.0
var mines: Array[Dictionary] = []
var grid := AStarGrid2D.new()
var solid := {}
var taken := {}
var time: float = 0.0
var next_wave: float = 140.0
var wave_level: int = 0
var next_think: float = 4.0
var retreat_until: float = 0.0
var retreat_used: bool = false
var regroup := Vector2.ZERO
var origin: Array[Vector2] = []
var vault: Vector2
var fountain: Vector2
var forge: Vector2
var rapier := Vector2.INF
var carrier: Piece
var rapier_expiry: float = -1.0
var wave_count: int = 0
var ended: bool = false
var serial: int = 0

func _init(theater: Dictionary, player_race: int = 8, enemy_race: int = 3, level: int = 1, starter: String = "") -> void:
	spec = theater
	roster = JSON.parse_string(FileAccess.get_file_as_string("res://assets/roster.json"))
	races = [player_race,enemy_race]
	difficulty = clampi(level,0,2)
	var size := int(spec.grid_size)
	grid.region = Rect2i(0, 0, size, size)
	grid.cell_size = Vector2.ONE * int(spec.cell_size)
	grid.offset = grid.cell_size * 0.5
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for y in size:
		var row: String = spec.rows[y]
		for x in size:
			if row[x] == "1":
				var c := Vector2i(x,y)
				solid[c] = true
				grid.set_point_solid(c)
	for m in spec.mines:
		mines.append({"pos": point(m.p), "gold": int(m.gold)})
	vault = point(spec.vault)
	fountain = point(spec.fountain)
	forge = point(spec.forge)
	for side in 2:
		var home := point(spec.homes[side])
		origin.append(home)
		var f := faction(side)
		spawn_entry(f.core,side,home)
		spawn_entry(f.production,side,free_site(home + Vector2(104,44),2))
		for food in f.buildings:
			if data(food).supply >= 5 and data(food).tier == 1:
				spawn_entry(food,side,free_site(home+Vector2(96,-78),2))
				break
		for k in 7:
			var wood := near(home+Vector2(136+k*14, -114+(k%3)*26))
			woods.append({"pos":wood,"wood":1400})
		for i in 5:
			var worker := spawn_entry(f.worker,side,near(home+Vector2(-58+i*24,70+(i%2)*20)))
			worker.goal = "gather"
			worker.resource = "wood" if i >= 3 else "gold"
		for i in 3:
			spawn_entry(f.ranged if i == 2 else f.starter,side,near(home+Vector2(-80+i*29,-72)))
		var hero: String = starter if side == 0 and starter in f.heroes else f.heroes[0]
		spawn_entry(hero,side,near(home+Vector2(-84,20)))
	spawn_vault()

func point(a: Array) -> Vector2:
	return Vector2(a[0], a[1])

func cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / grid.cell_size.x), floori(p.y / grid.cell_size.y))

func open(p: Vector2) -> bool:
	var c := cell(p)
	return grid.region.has_point(c) and not grid.is_point_solid(c)

func near(p: Vector2) -> Vector2:
	if open(p):
		return p
	var center := cell(p)
	for r in range(1, 9):
		var best := Vector2.INF
		var dist := INF
		for y in range(-r, r + 1):
			for x in range(-r, r + 1):
				if max(abs(x), abs(y)) != r:
					continue
				var c := center + Vector2i(x, y)
				if not grid.region.has_point(c) or grid.is_point_solid(c):
					continue
				var q := grid.get_point_position(c)
				var d := q.distance_squared_to(p)
				if d < dist:
					dist = d
					best = q
		if best.is_finite():
			return best
	return p

func free_site(p: Vector2, spread: int) -> Vector2:
	for ring in range(1, 9):
		for i in 12:
			var q := p + Vector2.RIGHT.rotated(i * TAU / 12.0) * ring * 28.0
			if open(q) and open(q + Vector2(spread * 10, 0)) and open(q - Vector2(spread * 10, 0)) and open(q + Vector2(0, spread * 10)) and open(q - Vector2(0, spread * 10)):
				return q
	return Vector2.INF

func spawn(kind: String, side: int, pos: Vector2, tier: int = 0) -> Piece:
	serial += 1
	var u := Piece.new()
	u.number = serial
	u.kind = kind
	u.side = side
	u.pos = pos
	u.title = kind.capitalize()
	u.max_hp = HP[kind] + (tier * 23 if kind == "wave" else 0)
	u.hp = u.max_hp
	match kind:
		"core":
			u.radius = 33
			u.armor = 8
		"foundry":
			u.radius = 25
			u.damage = 16
			u.reach = 138
		"rifle":
			u.damage = 28
			u.reach = 98
		"ace":
			u.radius = 15
			u.damage = 55
			u.reach = 114
		"wave":
			u.damage = 18 + tier * 4
			u.reach = 35
		"golem":
			u.radius = 21
			u.damage = 102
			u.armor = 14
			u.reach = 65
		"boss":
			u.radius = 27
			u.damage = 158
			u.armor = 18
			u.reach = 79
	units.append(u)
	if u.structure():
		footprint(u, 1)
	return u

func footprint(u: Piece, change: int) -> void:
	var center := cell(u.pos)
	for y in range(-2,3):
		for x in range(-2,3):
			var c := center + Vector2i(x,y)
			if not grid.region.has_point(c) or grid.get_point_position(c).distance_to(u.pos) > u.radius * 0.78:
				continue
			taken[c] = maxi(0, int(taken.get(c,0)) + change)
			grid.set_point_solid(c, solid.has(c) or taken[c] > 0)

func route(u: Piece, dest: Vector2) -> void:
	var from := cell(near(u.pos))
	var to := cell(near(dest))
	u.path = PackedVector2Array()
	u.waypoint = 0
	u.next_route = time + 0.85
	if u.airborne:
		u.path.append(dest.clamp(Vector2(25,25),Vector2(3175,3175)))
		return
	if not grid.region.has_point(from) or not grid.region.has_point(to):
		return
	u.path = grid.get_point_path(from, to)
	if u.path.size() > 1:
		u.waypoint = 1
	if not u.path.is_empty() and open(dest):
		u.path.append(dest)

func order(u: Piece, dest: Vector2, goal: String, focus: Piece = null) -> void:
	if not u.alive() or u.structure():
		return
	u.dest = dest
	u.goal = goal
	u.focus = focus
	route(u,dest)

func owned(side: int, kind: String) -> Array[Piece]:
	var result: Array[Piece] = []
	for u in units:
		if u.side == side and u.kind == kind and u.alive():
			result.append(u)
	return result

func find_close(p: Vector2, side: int, radius: float, hostile: bool = false) -> Piece:
	var chosen: Piece
	var best := radius * radius
	for u in units:
		if not u.alive() or ((u.side == side) if hostile else (u.side != side)):
			continue
		var d := u.pos.distance_squared_to(p)
		if d < best:
			best = d
			chosen = u
	return chosen

func train(side: int, kind: String) -> bool:
	var f := faction(side)
	if kind == "engineer":
		return train_entry(side,f.worker)
	if kind == "ace":
		for code in f.heroes:
			if train_entry(side,code):
				return true
		return false
	return train_entry(side,f.starter)

func build(side: int, kind: String, p: Vector2) -> bool:
	return build_entry(side,faction(side).core if kind == "core" else faction(side).production,p)

func find_worker(side: int, p: Vector2, distance: float) -> Piece:
	var result: Piece
	for u in owned(side,"engineer"):
		var d := u.pos.distance_to(p)
		if d < distance:
			distance = d
			result = u
	return result

func available_mine(p: Vector2, side: int, relocate: bool = false) -> int:
	var best := INF
	var index := -1
	for i in mines.size():
		var mine: Dictionary = mines[i]
		var pos: Vector2 = mine.pos
		var dist := p.distance_squared_to(pos)
		if mine.gold <= 0 or dist >= best:
			continue
		if relocate and (dist < 105000.0 or pos.distance_to(origin[0]) < 290.0 or find_close(pos,side,155,true) != null):
			continue
		index = i
		best = dist
	return index

func mining(u: Piece) -> void:
	var cores := owned(u.side,"core")
	if cores.is_empty():
		return
	var sources := mines if u.resource == "gold" else woods
	if u.cargo == 0 and (u.mine < 0 or u.mine >= sources.size() or int(sources[u.mine][u.resource]) <= 0):
		u.mine = available_mine(u.pos,u.side) if u.resource == "gold" else wood_source(u.pos)
	if u.mine < 0 and u.cargo == 0:
		return
	var core: Piece = cores[0]
	for building in cores:
		if building.pos.distance_squared_to(u.pos) < core.pos.distance_squared_to(u.pos):
			core = building
	var p: Vector2 = near(core.pos) if u.cargo > 0 else sources[u.mine].pos
	if u.pos.distance_to(p) < (49.0 if u.cargo > 0 else 23.0):
		if time < u.ready:
			return
		if u.cargo != 0:
			if u.resource == "gold":
				gold[u.side] += u.cargo
			else:
				lumber[u.side] += u.cargo
			u.cargo = 0
			if not u.pending_resource.is_empty():
				u.resource = u.pending_resource
				u.mine = u.pending_mine
				u.pending_resource = ""
		else:
			var load := 22 if u.resource == "gold" else 12
			if races[u.side] == 8:
				load = int(round(load*1.25))
			u.cargo = mini(load,int(sources[u.mine][u.resource]))
			sources[u.mine][u.resource] -= u.cargo
		u.ready = time+0.9
		u.next_route = 0.0
	elif u.next_route <= time and (u.waypoint >= u.path.size() or p.distance_to(u.dest) > 12.0):
		u.dest = p
		route(u,p)

func ward_active() -> bool:
	for u in units:
		if u.alive() and u.kind == "golem":
			return true
	return false

func can_hit(u: Piece, other: Piece) -> bool:
	return other != null and other.alive() and other.side != u.side and (u.anti_air if other.airborne else u.hit_ground) and (other.kind != "boss" or not ward_active())

func enemy_for(u: Piece, radius: float) -> Piece:
	var closest: Piece
	var left := radius * radius
	for other in units:
		if not can_hit(u,other):
			continue
		if u.side == NEUTRAL and other.side == NEUTRAL:
			continue
		var d := u.pos.distance_squared_to(other.pos)
		if d < left:
			left = d
			closest = other
	return closest

func strike(u: Piece, target: Piece) -> void:
	if not can_hit(u,target):
		return
	u.cooldown = u.rate*.73 if u == carrier else u.rate
	u.firing = 0.19
	u.shot = target.pos
	u.orient = u.pos.direction_to(target.pos)
	target.last_hit = time
	var bonus := 225.0 if u == carrier else 0.0
	if u.kind == "ace" and u.hp <= u.max_hp * 0.5:
		bonus += 0.25 * u.damage
		u.cooldown *= 0.78
	var weight := 1.60 if u.flavor == "siege" and target.structure() else 1.0
	impact(u,target,(u.damage+bonus)*weight)

func impact(u: Piece, target: Piece, damage: float) -> void:
	if not target.alive() or (target.kind == "boss" and ward_active()):
		return
	target.last_hit = time
	var reduction := 0.55 if target.ward_until > time else 1.0
	target.hp -= damage * reduction * 100.0 / (100.0 + 5.0*target.armor)
	if target.hp <= 0:
		on_death(target,u)

func on_death(dead: Piece, killer: Piece) -> void:
	if dead.structure():
		footprint(dead,-1)
	if dead == carrier:
		dead.max_hp -= 450.0
		dead.armor -= 12.0
		carrier = null
		rapier = near(dead.pos)
		rapier_expiry = time+120
		notice.emit("The Rapier carrier fell")
	if dead.kind == "boss":
		rapier = near(dead.pos)
		rapier_expiry = time+120
		notice.emit("Divine Rapier is loose")
	if dead.kind == "wave":
		wave_count -= 1
	if killer.side < 2 and dead.side == NEUTRAL:
		var bounty := 17 + 6*wave_level if dead.kind == "wave" else (1000 if dead.kind == "boss" else 175)
		var experience := 22 + 8*wave_level if dead.kind == "wave" else (640 if dead.kind == "boss" else 165)
		gold[killer.side] += bounty
		for hero in owned(killer.side,"ace"):
			if hero.pos.distance_to(dead.pos) < 170:
				var old_level := mini(10, 1 + hero.xp / 150)
				hero.xp += experience
				var new_level := mini(10, 1 + hero.xp / 150)
				if new_level > old_level:
					hero.max_hp += 40 * (new_level-old_level)
					hero.hp += 40 * (new_level-old_level)
					hero.damage += 6 * (new_level-old_level)

func purchase(hero: Piece, index: int) -> bool:
	if hero == null or not hero.alive() or not hero.kind == "ace" or index <= hero.perk or index < 0 or index >= FORGE.size() or time < 260.0 or hero.pos.distance_to(forge)>80:
		return false
	var gear: Array = FORGE[index]
	if hero.xp < gear[2] or gold[hero.side] < gear[1]:
		return false
	gold[hero.side] -= gear[1]
	if hero.perk >= 0:
		var previous: Array = FORGE[hero.perk]
		hero.damage -= previous[3]
		hero.armor -= previous[4]
		hero.max_hp -= previous[5]
	hero.perk = index
	hero.damage += gear[3]
	hero.armor += gear[4]
	hero.max_hp += gear[5]
	hero.hp = minf(hero.max_hp, hero.hp + gear[5])
	if hero.side == 0:
		notice.emit("Equipped " + gear[0])
	return true

func spawn_vault() -> void:
	spawn("boss",NEUTRAL,near(vault))
	for j in 4:
		spawn("golem",NEUTRAL,near(vault+Vector2.RIGHT.rotated(PI/4+j*TAU/4)*53))

func spawn_wave() -> void:
	wave_level = mini(12,1+floori((time-140.0)/155.0))
	wave_count = mini(12,7+wave_level)
	for j in wave_count:
		spawn("wave", NEUTRAL,near(fountain+Vector2.RIGHT.rotated(j*TAU/wave_count)*61.0),wave_level)
	next_wave = time+70
	if wave_level == 1:
		notice.emit("Fountain creeps have spawned")

func move_piece(u: Piece, dt: float) -> void:
	if u.waypoint >= u.path.size():
		return
	var aim: Vector2 = u.path[u.waypoint]
	if u.pos.distance_to(aim) < 9:
		u.waypoint += 1
		return
	var speed := 47.0 if u.side == NEUTRAL else u.speed
	var dir := u.pos.direction_to(aim)
	var offset := Vector2.ZERO
	for ally in units:
		if ally == u or ally.side != u.side or not ally.alive() or ally.structure():
			continue
		var v := u.pos - ally.pos
		var d := v.length()
		if d < 20.0:
			offset += (v.normalized() if d > 0.01 else dir.orthogonal() * (1 if u.number % 2 == 0 else -1)) * (20-d)/23.0
	var next := u.pos + (dir + offset.limit_length(0.52)).normalized() * minf(speed*dt,u.pos.distance_to(aim))
	if u.airborne or open(next):
		u.orient = dir
		u.pos = next
	elif open(u.pos + dir * speed * dt):
		u.pos += dir * speed * dt
	elif time >= u.next_route:
		route(u,u.dest)

func mobile(u: Piece, dt: float) -> void:
	if u.goal == "gather" and u.kind == "engineer":
		mining(u)
	if u.side == NEUTRAL:
		var anchor := fountain if u.kind == "wave" else vault
		if u.pos.distance_to(anchor) > (195.0 if u.kind == "wave" else 155.0):
			u.focus = null
			if time >= u.next_route:
				order(u,anchor,"move")
			move_piece(u,dt)
			return
		if u.goal == "move" and u.waypoint >= u.path.size():
			u.goal = "idle"
	if u.flavor == "support" and u.goal != "move" and u.cooldown <= 0:
		for ally in units:
			if ally != u and ally.side == u.side and ally.alive() and not ally.structure() and ally.hp < ally.max_hp*.78 and ally.pos.distance_to(u.pos)<110:
				ally.hp = minf(ally.max_hp,ally.hp+24.)
				u.cooldown = 2.4
				break
	if u.damage > 0 and u.goal != "move":
		var enemy := u.focus
		if enemy == null or not enemy.alive() or (enemy.kind=="boss" and ward_active()):
			u.focus = null
			enemy = enemy_for(u, u.reach+48.0)
		if enemy != null:
			if u.pos.distance_to(enemy.pos) <= u.reach + enemy.radius:
				if u.cooldown <= 0:
					strike(u,enemy)
				return
			if time >= u.next_route:
				route(u,enemy.pos)
			move_piece(u,dt)
			return
	if u.focus != null and not u.focus.alive():
		u.focus = null
	if u.goal == "advance" and u.waypoint >= u.path.size() and u.pos.distance_to(u.dest) > 30.0 and time >= u.next_route:
		route(u,u.dest)
	move_piece(u,dt)

func force(side: int) -> Array[Piece]:
	var result: Array[Piece] = []
	for u in units:
		if u.alive() and u.side==side and (u.kind=="ace" or u.kind=="rifle"):
			result.append(u)
	return result

func deploy(side: int, dest: Vector2) -> void:
	var index := 0
	for u in force(side):
		var point := dest+Vector2.RIGHT.rotated(index*2.399963)*minf(50.0,10.0*sqrt(index))
		var already_going := u.goal == "advance" and u.dest.distance_to(point) < 35 and (u.waypoint < u.path.size() or u.pos.distance_to(point) < 45)
		if not already_going and u.firing <= 0.0:
			order(u,point,"advance")
		index += 1

func hit_near(side: int, position: Vector2, radius: float) -> Piece:
	var nearest: Piece
	var best := radius*radius
	for u in units:
		if u.alive() and u.side == 1-side and (u.damage > 0 or u.structure()):
			var d := u.pos.distance_squared_to(position)
			if d < best:
				best = d
				nearest = u
	return nearest

func army_power(side: int, position: Vector2 = Vector2.INF, radius: float = 0.) -> float:
	var strength := 0.
	for u in force(side):
		if position.is_finite() and u.pos.distance_to(position)>radius:
			continue
		var base := maxf(10.,u.damage)/maxf(.75,u.rate)
		strength += (base*.021+u.hp*.0027)*(1.14 if u.airborne else 1.)
	return strength

func pressure_target() -> Piece:
	var best: Piece
	var value := -INF
	var army := force(1)
	if army.is_empty():
		return null
	var anchor := army[0].pos
	for enemy in units:
		if not enemy.alive() or not enemy.structure() or enemy.side != 0:
			continue
		var garrison := army_power(0,enemy.pos,255)
		var defenses := 0.0
		for structure in owned(0,"foundry"):
			if structure.damage > 0 and structure.pos.distance_to(enemy.pos) < 190:
				defenses += structure.damage*.016
		var score := 11.0 if enemy.kind=="core" else 8.0+minf(5.0,data(enemy.code).trains.size()*1.4)
		score += (1.-enemy.hp/enemy.max_hp)*8.0
		score -= anchor.distance_to(enemy.pos)/210.0 + garrison*.82 + defenses
		if score > value:
			value = score
			best = enemy
	return best

func orders_for_siege(target: Piece) -> void:
	var index := 0
	for u in force(1):
		var direction := target.pos.direction_to(u.pos)
		var point := target.pos + direction.rotated((index%5-2)*.18) * (32.0 if u.reach<60 else minf(125.,u.reach*.76))
		var urgent := not u.focus or not u.focus.alive() or u.focus==target
		if urgent and (u.goal!="advance" or u.dest.distance_to(point)>56 or (u.waypoint>=u.path.size() and u.pos.distance_to(point)>65)) and u.firing<=0.0:
			order(u,point,"advance",target if u.flavor=="siege" else null)
		index += 1

func total_code(side: int, code: String) -> int:
	var n := 0
	for u in units:
		if u.alive() and u.side == side:
			if u.code == code or u.queue_code == code:
				n += 1
	return n

func choose_build(code: String, home: Piece) -> bool:
	var info := data(code)
	if home == null or info.is_empty() or not funds(1,info) or not has_requirements(1,info):
		return false
	if not bot_blueprint.is_empty():
		return false
	for k in 8:
		var bearing := TAU*float((k+roundi(time/10))%8)/8.
		var p := free_site(home.pos+Vector2.RIGHT.rotated(bearing)*(88.+(k%3)*25.),2)
		var cleared := p.is_finite()
		for u in units:
			if u.alive() and u.structure() and p.distance_to(u.pos)<u.radius+40:
				cleared=false
				break
		if cleared and hit_near(1,p,100) == null:
			var worker := find_worker(1,p,700)
			if worker == null:
				return false
			if build_entry(1,code,p):
				return true
			bot_blueprint=code
			bot_builder=worker
			bot_build_pos=p
			bot_build_until=time+38.
			order(worker,p,"move")
			return true
	return false

func advance_blueprint() -> void:
	if bot_blueprint.is_empty():
		return
	if bot_builder == null or not bot_builder.alive() or time>=bot_build_until or hit_near(1,bot_build_pos,100)!=null:
		bot_blueprint=""
		bot_builder=null
		return
	if build_entry(1,bot_blueprint,bot_build_pos):
		bot_blueprint=""
		bot_builder=null

func meet_prerequisite(info: Dictionary, home: Piece) -> bool:
	var f := faction(1)
	for need in info.requires:
		if owns_code(1,need):
			continue
		if need in f.tier:
			if home != null:
				for upgrade in data(home.code).upgrades:
					if upgrade in f.tier and upgrade_entry(home,upgrade):
						return true
		elif need in f.buildings and total_code(1,need)==0:
			if choose_build(need,home):
				return true
	return false

func armor_mix() -> String:
	var flyers := 0
	var ground := 0
	for foe in force(0):
		if foe.airborne:
			flyers += 1
		else:
			ground += 1
	if flyers >= 2:
		return "anti_air"
	if time > 235 and ground < 12:
		return "siege"
	return "ranged"

func develop(home: Piece, under_attack: bool) -> void:
	if home == null or time < home.building_until:
		return
	advance_blueprint()
	var f := faction(1)
	var food := supply(1)
	if food.y - food.x < 7:
		for code in f.buildings:
			var b := data(code)
			if b.supply > 0 and choose_build(code,home):
				break
	var workers := owned(1,"engineer").size()
	if workers < (6 if difficulty==2 else 5):
		train_entry(1,f.worker)
	if total_code(1,f.production)==0:
		choose_build(f.production,home)
		return
	var army := force(1)
	if not under_attack and army.size() >= (5 if difficulty==2 else 7):
		var target_tier := 3 if time>270 else 2 if time>105 else 1
		if hq_tier(1)<target_tier and hq_tier(1)>0:
			var tier_code: String = f.tier[hq_tier(1)]
			var info := data(tier_code)
			if not upgrade_entry(home,tier_code):
				meet_prerequisite(info,home)
	if army.size() >= 5 and owned(1,"ace").size()<hq_tier(1):
		for hero in f.heroes:
			if can_train(1,hero) and train_entry(1,hero):
				break
			if total_code(1,hero)==0:
				for b in data(hero).producer:
					if total_code(1,b)==0 and choose_build(b,home):
						break
			if not bot_blueprint.is_empty():
				break

	var desired := armor_mix()
	var picks: Array = f.units.duplicate()
	picks.sort_custom(func(a, b): return troop_grade(data(a),desired)>troop_grade(data(b),desired))
	var trained := 0
	for code in picks:
		if train_entry(1,code):
			trained += 1
			if trained >= (3 if difficulty==2 else 2):
				break
	if not under_attack and army.size()>=6 and bot_blueprint.is_empty() and gold[1]>410:
		for code in picks:
			var advanced := data(code)
			if advanced.tier>hq_tier(1) or advanced.gold<110 or not has_requirements(1,advanced):
				continue
			for b in advanced.producer:
				if total_code(1,b) < (1 if b != f.production else 2) and choose_build(b,home):
					return

func troop_grade(info: Dictionary, desired: String) -> float:
	var stock := total_code(1,info.id)
	var bias := 0.0
	match desired:
		"anti_air":
			bias = 4.0 if info.air else -3.0
		"siege":
			bias = 3.0 if info.role=="siege" and stock<4 else 0.0
		_:
			bias = 1.75 if info.role=="ranged" and stock<4 else 0.0
	return bias+float(info.damage)*.026+float(info.hp)*.0015-float(info.gold)*.003-stock*.75

func bot() -> void:
	var cores := owned(1,"core")
	var home: Piece = cores[0] if not cores.is_empty() else null
	for h in cores:
		if h.pos.distance_to(origin[1])<home.pos.distance_to(origin[1]):
			home = h
	var attack := hit_near(1,origin[1],170)
	if retreat_until > time:
		if find_worker(1,regroup,110) != null and build(1,"core",regroup):
			retreat_until = 0.0
			notice.emit("Enemy core under construction")
		return
	if not retreat_used and home != null and home.hp < home.max_hp*.33 and home.last_hit+18>time and funds(1,data(faction(1).core)):
		var mine := available_mine(home.pos,1,true)
		if mine >= 0 and owned(1,"engineer").size() >= 2:
			var p: Vector2 = mines[mine].pos
			regroup = free_site(p,3)
			if regroup.is_finite():
				retreat_used = true
				retreat_until = time+100.
				var i := 0
				for u in owned(1,"engineer"):
					order(u,regroup+Vector2.RIGHT.rotated(i*TAU/5)*40,"move")
					i += 1
					if i == 5:
						break
				deploy(1,regroup)
				return
	for worker in owned(1,"engineer"):
		if worker != bot_builder and worker.goal == "move" and worker.waypoint >= worker.path.size():
			worker.goal = "gather"
			worker.mine = -1
	develop(home,attack!=null)
	var army := force(1)
	var heroes := owned(1,"ace")
	for h in heroes:
		if h.hp<h.max_hp*.23 and home!=null and h.pos.distance_to(home.pos)>85.:
			order(h,near(home.pos),"move")
		elif difficulty>0 and enemy_for(h,180.) != null:
			for slot in range(3,-1,-1):
				if hero_skill(h,slot):
					break
	if attack != null:
		siege_until=0.0
		deploy(1,attack.pos)
		return
	if army.size()<4:
		return
	var target := pressure_target()
	if target != null and time >= 190-32*difficulty and army.size()>=9-difficulty*2:
		var strength := army_power(1)
		var guards := army_power(0,target.pos,245)
		var bare := guards <= strength*(.72+difficulty*.1)
		if (bare and time>=relief_until) or (siege_until>time and guards<strength*1.37):
			if siege_until <= time:
				siege_until=time+68.
			orders_for_siege(target)
			return
		if siege_until>time:
			siege_until=0.0
			relief_until=time+20.
			deploy(1,near((target.pos+origin[1])*.5))
			return
	if not heroes.is_empty():
		var h := heroes[0]
		if rapier.is_finite() and h.pos.distance_to(rapier) < maxf(75.,(rapier_expiry-time)*54):
			deploy(1,rapier)
			return
		if time>=260 and h.pos.distance_to(forge)<680:
			for i in range(3,-1,-1):
				if h.perk<i and h.xp>=FORGE[i][2] and gold[1]>=FORGE[i][1]+180:
					if not purchase(h,i):
						deploy(1,forge)
					return
		if time>=525 and h.xp>=340 and army.size()>=12 and not owned(NEUTRAL,"boss").is_empty():
			deploy(1,vault)
			return
	if wave_count>0 and time>=150:
		deploy(1,fountain)
	elif target != null and army.size()>=7:
		orders_for_siege(target)
	else:
		deploy(1,near(point(spec.crown)))

func tick(dt: float) -> void:
	if ended:
		return
	time += dt
	if wave_count == 0 and time >= next_wave:
		spawn_wave()
	if carrier == null and rapier.is_finite():
		if time >= rapier_expiry:
			rapier = Vector2.INF
			spawn_vault()
			notice.emit("The Iron Vault has reclaimed the Rapier")
		else:
			for hero in units:
				if hero.kind == "ace" and hero.alive() and hero.pos.distance_to(rapier) < 23:
					carrier = hero
					hero.max_hp += 450.0
					hero.hp += 450.0
					hero.armor += 12.0
					rapier = Vector2.INF
					notice.emit("Divine Rapier equipped")
					break
	for u in units.duplicate():
		if not u.alive():
			continue
		u.cooldown = maxf(0,u.cooldown-dt)
		u.firing = maxf(0,u.firing-dt)
		if u.kind == "ace" and time-u.last_hit>4 and u.pos.distance_to(origin[u.side])<110:
			u.hp = minf(u.max_hp,u.hp+dt*19.)
		if u.structure():
			finish_production(u)
			if time < u.building_until:
				u.hp = minf(u.max_hp,u.hp+u.max_hp*dt*0.11)
			elif u.damage > 0 and u.cooldown <= 0:
				var enemy := enemy_for(u,u.reach)
				if enemy != null:
					strike(u,enemy)
		else:
			mobile(u,dt)
	if time >= next_think:
		next_think = time+(9.0-2.4*difficulty)
		bot()
		units.assign(units.filter(func(u): return u.alive()))
		for side in 2:
			if owned(side,"core").is_empty() and owned(side,"foundry").is_empty():
				ended = true
				finished.emit(1-side)

func faction(side: int) -> Dictionary:
	return roster.factions[races[side]]

func data(code: String) -> Dictionary:
	return roster.units.get(code,{})

func race_name(side: int) -> String:
	return faction(side).name

func faction_color(side: int) -> Color:
	return Color.html(faction(side).color)

func spawn_entry(code: String, side: int, p: Vector2) -> Piece:
	var info := data(code)
	var role := {"worker":"engineer","unit":"rifle","hero":"ace","core":"core","building":"foundry"}
	var u := spawn(role[info.kind],side,p)
	u.code = code
	u.title = info.name
	u.art = info.portrait
	u.flavor = info.role
	u.damage = info.damage
	u.armor = info.armor
	u.max_hp = info.hp
	u.hp = u.max_hp
	u.reach = info.range
	u.rate = info.cooldown
	u.speed = info.speed
	u.airborne = info.role == "air"
	u.anti_air = info.air
	u.hit_ground = info.ground
	u.skills = info.skills
	return u

func owns_code(side: int, code: String) -> bool:
	for u in units:
		if u.side == side and u.code == code and u.alive() and time >= u.building_until:
			return true
	# A hall upgraded to a later tier also meets lower-tier prerequisites.
	var tech: Array = faction(side).tier
	return code in tech and tech.find(code) < hq_tier(side)

func hq_tier(side: int) -> int:
	var top := 0
	var tech: Array = faction(side).tier
	for core in owned(side,"core"):
		if time >= core.building_until:
			top = maxi(top,tech.find(core.code)+1)
	return top

func supply(side: int) -> Vector2i:
	var used := 0
	var cap := 0
	for u in units:
		if u.alive() and u.side == side and not u.code.is_empty():
			var info := data(u.code)
			cap += int(info.supply) if time >= u.building_until else 0
			used += int(info.food)
			if not u.queue_code.is_empty() and not u.queue_upgrade:
				used += int(data(u.queue_code).food)
	return Vector2i(used, mini(100,cap))

func funds(side: int, info: Dictionary) -> bool:
	return gold[side] >= info.gold and lumber[side] >= info.wood

func has_requirements(side: int, info: Dictionary) -> bool:
	for need in info.requires:
		if not owns_code(side,need):
			return false
	return true

func pay(side: int, info: Dictionary) -> void:
	gold[side] -= int(info.gold)
	lumber[side] -= int(info.wood)

func can_train(side: int, code: String) -> bool:
	var info := data(code)
	if info.is_empty() or info.race != races[side] or info.kind not in ["worker","unit","hero"] or not funds(side,info) or not has_requirements(side,info):
		return false
	var food := supply(side)
	if food.x + int(info.food) > food.y:
		return false
	if info.kind == "hero":
		var count := 0
		for u in units:
			if not u.alive() or u.side != side:
				continue
			if u.code == code or u.queue_code == code:
				return false
			if u.kind == "ace" or (not u.queue_code.is_empty() and data(u.queue_code).kind == "hero"):
				count += 1
		if count >= hq_tier(side):
			return false
	return true

func train_entry(side: int, code: String) -> bool:
	if not can_train(side,code):
		return false
	var info := data(code)
	for u in units:
		if not u.alive() or u.side != side or not u.structure() or time < u.building_until or not u.queue_code.is_empty():
			continue
		if code not in data(u.code).trains:
			continue
		pay(side,info)
		u.queue_code = code
		u.queue_upgrade = false
		u.ready = time + clampf(float(info.seconds)*.21,3.0,16.0)
		return true
	return false

func upgrade_entry(u: Piece, code: String) -> bool:
	var info := data(code)
	if u == null or not u.alive() or not u.structure() or not u.queue_code.is_empty() or time < u.building_until or info.is_empty() or code not in data(u.code).upgrades:
		return false
	if not funds(u.side,info) or not has_requirements(u.side,info):
		return false
	pay(u.side,info)
	u.queue_code = code
	u.queue_upgrade = true
	u.ready = time+clampf(float(info.seconds)*.28,7.0,24.0)
	return true

func finish_production(u: Piece) -> void:
	if u.queue_code.is_empty() or time < u.ready:
		return
	var code := u.queue_code
	u.queue_code = ""
	if u.queue_upgrade:
		var info := data(code)
		var fraction := u.hp/u.max_hp
		u.title = info.name
		u.art = info.portrait
		u.code = code
		u.max_hp = info.hp
		u.hp = maxf(1,u.max_hp*fraction)
		u.damage = info.damage
		u.armor = info.armor
		u.reach = info.range
		u.anti_air = info.air
		u.hit_ground = info.ground
		u.rate = info.cooldown
	else:
		var recruit := spawn_entry(code,u.side,near(u.pos+Vector2(45,24)))
		if recruit.kind == "engineer":
			recruit.goal = "gather"
			if owned(u.side,"engineer").size() % 3 == 0:
				recruit.resource = "wood"

func build_entry(side: int, code: String, p: Vector2) -> bool:
	var info := data(code)
	if info.is_empty() or code not in data(faction(side).worker).builds or not p.is_finite() or not open(p):
		return false
	if info.kind not in ["building","core"] or not funds(side,info) or not has_requirements(side,info):
		return false
	var worker := find_worker(side,p,145)
	if worker == null or find_close(p,side,65,true) != null:
		return false
	for u in units:
		if u.alive() and u.structure() and u.pos.distance_to(p) < u.radius + 35:
			return false
	pay(side,info)
	var new_base := spawn_entry(code,side,p)
	new_base.hp = .26*new_base.max_hp
	new_base.building_until = time + clampf(float(info.seconds)*.23,4.5,17.0)
	worker.goal = "gather"
	worker.mine = -1
	if info.kind == "core" and side == 1:
		origin[side] = p
	return true

func gather_at(u: Piece, p: Vector2) -> bool:
	var gap := 38.0
	var index := -1
	var resource := ""
	for i in mines.size():
		var distance := p.distance_to(mines[i].pos)
		if distance < gap and int(mines[i].gold) > 0:
			index = i
			resource = "gold"
			gap = distance
	for i in woods.size():
		var distance := p.distance_to(woods[i].pos)
		if distance < gap and int(woods[i].wood) > 0:
			index = i
			resource = "wood"
			gap = distance
	if index < 0:
		return false
	if u.cargo > 0 and u.resource != resource:
		u.pending_resource = resource
		u.pending_mine = index
		u.goal = "gather"
		return true
	u.resource = resource
	u.mine = index
	var sources := mines if resource == "gold" else woods
	order(u,sources[index].pos,"gather")
	return true

func wood_source(p: Vector2) -> int:
	var best := INF
	var index := -1
	for i in woods.size():
		var distance := p.distance_squared_to(woods[i].pos)
		if distance < best and int(woods[i].wood)>0:
			best = distance
			index = i
	return index

func hero_skill(hero: Piece, index: int) -> bool:
	if hero == null or not hero.alive() or hero.kind != "ace" or index < 0 or index >= hero.skills.size() or index > 3:
		return false
	var level := mini(10,1+hero.xp/150)
	if level < (6 if index == 3 else index+1) or hero.skill_ready[index] > time:
		return false
	var action: Array = hero.skills[index]
	var target := enemy_for(hero,200)
	var damage := 35.+float(level)*8.
	match action[1]:
		"mend":
			var target_friend := hero
			for u in units:
				if u.side == hero.side and not u.structure() and u.alive() and u.pos.distance_to(hero.pos)<160 and u.hp/u.max_hp < target_friend.hp/target_friend.max_hp:
					target_friend = u
			target_friend.hp = minf(target_friend.max_hp,target_friend.hp+damage*1.7)
		"guard":
			hero.ward_until = time+6.0
		"burst":
			if target == null:
				return false
			for other in units:
				if other.alive() and other.side != hero.side and other.pos.distance_to(target.pos)<75:
					impact(hero,other,damage*1.35)
			hero.firing = .19
			hero.shot = target.pos
		_:
			if target == null:
				return false
			impact(hero,target,damage*1.6)
			target.cooldown = maxf(1.7,target.cooldown)
			hero.firing = .19
			hero.shot = target.pos
	hero.skill_ready[index] = time+(24.0 if index == 3 else 9.0+index*3.0)
	if hero.side == 0:
		notice.emit(str(action[0]))
	return true
