extends RefCounted

signal notice(message: String)
signal finished(winner: int)

const COST := {"core": 460, "foundry": 220, "engineer": 80, "rifle": 115, "ace": 265}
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

func _init(data: Dictionary) -> void:
	spec = data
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
		spawn("core", side, home)
		spawn("foundry", side, free_site(home + Vector2(104, 44), 2))
		for i in 4:
			var worker := spawn("engineer", side, near(home + Vector2(-50 + i * 23, 70 + (i % 2) * 20)))
			worker.goal = "gather"
		for i in 3:
			spawn("rifle", side, near(home + Vector2(-80 + i * 29, -72)))
		spawn("ace", side, near(home + Vector2(-84, 20)))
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
	var buildings := owned(side,"core" if kind == "engineer" else "foundry")
	if gold[side] < COST[kind] or buildings.is_empty() or owned(side,kind).size() >= (1 if kind == "ace" else 28):
		return false
	for u in buildings:
		if time >= u.ready and time >= u.building_until:
			gold[side] -= COST[kind]
			u.ready = time + (6.0 if kind == "ace" else 3.2)
			var unit := spawn(kind,side,near(u.pos + Vector2(45,30)))
			if kind == "engineer":
				unit.goal = "gather"
			return true
	return false

func build(side: int, kind: String, p: Vector2) -> bool:
	var worker := find_worker(side,p,128)
	if worker == null or gold[side] < COST[kind] or not p.is_finite() or not open(p):
		return false
	var enemy := find_close(p,side,75,true)
	if enemy != null:
		return false
	for u in units:
		if u.alive() and u.structure() and u.pos.distance_to(p) < u.radius + 39:
			return false
	gold[side] -= COST[kind]
	var new_base := spawn(kind,side,p)
	new_base.hp = 0.28 * new_base.max_hp
	new_base.building_until = time+9.0
	worker.goal = "gather"
	if kind == "core" and side == 1:
		origin[side] = p
	return true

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
	if u.mine < 0 or mines[u.mine].gold <= 0:
		u.mine = available_mine(u.pos,u.side)
	if u.mine < 0:
		return
	var core: Piece = cores[0]
	for building in cores:
		if building.pos.distance_squared_to(u.pos) < core.pos.distance_squared_to(u.pos):
			core = building
	var p: Vector2 = near(core.pos) if u.cargo > 0 else mines[u.mine].pos
	if u.pos.distance_to(p) < (49.0 if u.cargo > 0 else 23.0):
		if time < u.ready:
			return
		if u.cargo != 0:
			gold[u.side] += u.cargo
			u.cargo = 0
		else:
			u.cargo = mini(22, int(mines[u.mine].gold))
			mines[u.mine].gold -= u.cargo
		u.ready = time + 0.9
		u.next_route = 0.0
	elif u.next_route <= time and (u.waypoint >= u.path.size() or p.distance_to(u.dest) > 12.0):
		u.dest = p
		route(u,p)

func ward_active() -> bool:
	for u in units:
		if u.alive() and u.kind == "golem":
			return true
	return false

func enemy_for(u: Piece, radius: float) -> Piece:
	var closest: Piece
	var left := radius * radius
	for other in units:
		if other.side == u.side or not other.alive() or (other.kind == "boss" and ward_active()):
			continue
		if u.side == NEUTRAL and other.side == NEUTRAL:
			continue
		var d := u.pos.distance_squared_to(other.pos)
		if d < left:
			left = d
			closest = other
	return closest

func strike(u: Piece, target: Piece) -> void:
	if target.kind == "boss" and ward_active():
		return
	u.cooldown = 0.73 if u == carrier else 1.13
	u.firing = 0.19
	u.shot = target.pos
	u.orient = u.pos.direction_to(target.pos)
	target.last_hit = time
	var bonus := 225.0 if u == carrier else 0.0
	if u.kind == "ace" and u.hp <= u.max_hp * 0.5:
		bonus += 0.25 * u.damage
		u.cooldown *= 0.78
	target.hp -= (u.damage+bonus) * 100.0 / (100.0 + 5.0*target.armor)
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
	var speed := 68.0 if u.kind == "engineer" else (47.0 if u.side == NEUTRAL else 82.0)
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
	if open(next):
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

func bot() -> void:
	var side := 1
	var cores := owned(side,"core")
	var attack := find_close(origin[side],side,155,true)
	var home: Piece = cores[0] if not cores.is_empty() else null
	if retreat_until > time:
		if find_worker(side,regroup,90) != null and build(side,"core",regroup):
			retreat_until = 0.0
			notice.emit("Enemy core under construction")
		return
	if not retreat_used and home != null and home.hp < home.max_hp * 0.32 and home.last_hit+18 > time and gold[side]>=COST.core:
		var mine := available_mine(home.pos,side,true)
		if mine >= 0 and owned(side,"engineer").size() >= 2:
			var p: Vector2 = mines[mine].pos
			regroup = free_site(p,3)
			if regroup.is_finite():
				retreat_used = true
				retreat_until = time+100
				var count := 0
				for u in owned(side,"engineer"):
					order(u,regroup+Vector2.RIGHT.rotated(count*TAU/5)*40,"move")
					count += 1
					if count == 5:
						break
				deploy(side,regroup)
				return
	if home != null and time>=home.building_until and owned(side,"foundry").is_empty():
		var p := free_site(home.pos + Vector2(65, 48), 2)
		if p.is_finite():
			build(side,"foundry",p)
	for worker in owned(side,"engineer"):
		if worker.goal == "move" and worker.waypoint >= worker.path.size():
			worker.goal = "gather"
			worker.mine = -1
	if owned(side,"engineer").size() < 4:
		train(side,"engineer")
	if not train(side,"ace"):
		train(side,"rifle")
	if attack != null:
		deploy(side,attack.pos)
		return
	var assault := force(side)
	if assault.size() < 6:
		return
	var heroes := owned(side,"ace")
	if not heroes.is_empty():
		var hero := heroes[0]
		if rapier.is_finite() and hero.pos.distance_to(rapier) < maxf(75,(rapier_expiry-time)*54):
			deploy(side,rapier)
			return
		if time >= 260 and hero.pos.distance_to(forge) < 750:
			for i in range(3,-1,-1):
				if hero.perk < i and hero.xp >= FORGE[i][2] and gold[side] >= FORGE[i][1]+125:
					if not purchase(hero,i):
						deploy(side,forge)
					return
		if time >= 540 and hero.xp >= 350 and assault.size() >= 12 and not owned(NEUTRAL,"boss").is_empty():
			deploy(side,vault)
			return
	if wave_count > 0 and assault.size() < 16:
		deploy(side,fountain)
		return
	var enemy_bases := owned(0,"core")+owned(0,"foundry")
	if not enemy_bases.is_empty():
		deploy(side,enemy_bases[0].pos)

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
		if u.structure():
			if time < u.building_until:
				u.hp = minf(u.max_hp,u.hp+u.max_hp*dt*0.11)
			elif u.damage > 0 and u.cooldown <= 0:
				var enemy := enemy_for(u,u.reach)
				if enemy != null:
					strike(u,enemy)
		else:
			mobile(u,dt)
	if time >= next_think:
		next_think = time+8.4
		bot()
		units.assign(units.filter(func(u): return u.alive()))
		for side in 2:
			if owned(side,"core").is_empty() and owned(side,"foundry").is_empty():
				ended = true
				finished.emit(1-side)
