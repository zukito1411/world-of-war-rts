extends SceneTree

const Battle = preload("res://battle.gd")

func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/theater.json"))
	var game := Battle.new(data)
	assert(game.mines.size()==26 and game.mines[0].gold==65000)
	assert(game.roster.factions.size()==9)
	for side in 2:
		for p in [game.forge,game.fountain,game.vault,game.origin[1-side]]:
			var path := game.grid.get_id_path(game.cell(game.near(game.origin[side])),game.cell(game.near(p)))
			assert(not path.is_empty(),"A key objective is inaccessible")
	game.next_think = 9999
	for _i in 1250:
		game.tick(.05)
	assert(game.gold[0]>500 and game.gold[1]>500)
	assert(game.lumber[0]>150 and game.lumber[1]>150)
	print("Passed map navigation and actual gold and lumber deliveries.")

	var pilot := game.owned(0,"ace")[0]
	pilot.pos=game.forge
	pilot.xp=700
	game.gold[0]=2200
	game.time=259
	var original_damage := pilot.damage
	assert(not game.purchase(pilot,2))
	game.time=260
	assert(game.purchase(pilot,2) and pilot.damage==original_damage+64 and game.gold[0]==0)
	game.spawn_wave()
	var enemy := game.owned(2,"wave")[0]
	pilot.pos=enemy.pos+Vector2(13,5)
	enemy.hp=1
	var previous_xp := pilot.xp
	game.impact(pilot,enemy,50)
	assert(game.wave_count==7 and pilot.xp>previous_xp and game.gold[0]==23)
	for guard in game.owned(2,"golem"):
		guard.hp=0
	var boss := game.owned(2,"boss")[0]
	boss.hp=1
	pilot.pos=boss.pos+Vector2(5,8)
	game.strike(pilot,boss)
	assert(game.rapier.is_finite())
	pilot.pos=game.rapier
	game.tick(.05)
	assert(game.carrier==pilot)
	game.time+=200
	game.tick(.05)
	assert(game.carrier==pilot and game.owned(2,"boss").is_empty())
	pilot.hp=0
	game.on_death(pilot,boss)
	game.time=game.rapier_expiry-.15
	game.tick(.05)
	assert(game.owned(2,"boss").is_empty())
	game.tick(.20)
	assert(game.ward_active() and game.owned(2,"boss").size()==1 and game.owned(2,"golem").size()==4)
	print("Passed encounter XP, forge gates and the Rapier timer.")

	for faction in game.roster.factions:
		verify_roster(data, faction)
	print("Passed every faction's reachable production tree, train/upgrade orders, and roster spawning.")

	var siege := Battle.new(data,8,3,2)
	siege.time=255
	for n in 12:
		siege.spawn_entry(siege.faction(1).starter,1,siege.near(siege.origin[1]+Vector2(n*9,-50)))
	siege.wave_count=8
	siege.bot()
	var player_base:=siege.owned(0,"core")[0].pos
	assert(siege.siege_until>siege.time)
	assert(siege.force(1)[0].dest.distance_to(player_base)<550,"Insane AI abandoned open structures to farm")
	print("Passed Insane AI siege priority even with an active fountain wave.")

	var retreat := Battle.new(data,8,8,2)
	var core := retreat.owned(1,"core")[0]
	retreat.time=310
	core.hp=200
	core.last_hit=309
	retreat.gold[1]=900
	retreat.lumber[1]=600
	retreat.bot()
	assert(retreat.retreat_used and retreat.retreat_until>retreat.time and retreat.regroup.distance_to(core.pos)>200)
	var workers := retreat.owned(1,"engineer")
	for worker in workers:
		assert(worker.goal=="move" and not worker.path.is_empty())
		worker.pos=retreat.regroup+Vector2(30,30)
	retreat.bot()
	var core_price := int(retreat.data(retreat.faction(1).core).gold)
	assert(retreat.owned(1,"core").size()==2 and retreat.gold[1]==900-core_price and retreat.retreat_until==0)
	print("Passed AI retreat routes, paid construction, and completed replacement core.")
	quit()

func verify_roster(theater: Dictionary, f: Dictionary) -> void:
	var sim := Battle.new(theater,int(f.id),int(f.id),2,f.heroes[-1])
	assert(sim.owned(0,"ace")[0].code==f.heroes[-1] and not sim.owned(0,"ace")[0].skills.is_empty())
	assert(sim.owned(0,"core")[0].code==f.core)
	var available := {f.core:true,f.worker:true,f.production:true}
	var checked := false
	for iteration in 40:
		var old_count := available.size()
		for product in f.units+f.heroes+f.buildings+f.tier:
			if available.has(product):
				continue
			var can := false
			var info := sim.data(product)
			for producer in info.producer:
				can = can or available.has(producer)
			for req in info.requires:
				can = can and available.has(req)
			if can:
				available[product]=true
		if old_count==available.size():
			checked=true
			break
	assert(checked and available.size()==(f.units+f.heroes+f.buildings+f.tier+[f.worker]).size(), f.name)
	for id in f.buildings:
		var entry := sim.spawn_entry(id,0,sim.near(sim.origin[0]+Vector2(145,155)))
		assert(entry.code==id and not entry.title.is_empty() and entry.max_hp>0)
	# Exercise every production button with its actual producer, prerequisite and queue.
	sim.owned(0,"ace")[0].hp = 0
	sim.gold[0]=90000
	sim.lumber[0]=90000
	var hall := sim.owned(0,"core")[0]
	for id in f.tier.slice(1):
		assert(sim.upgrade_entry(hall,id), f.name+" upgrade "+id)
		sim.time=hall.ready
		sim.finish_production(hall)
		assert(hall.code==id)
	for id in [f.worker]+f.units+f.heroes:
		assert(sim.train_entry(0,id), f.name+" train "+id)
		var queued := false
		for producer in sim.units.duplicate():
			if producer.queue_code == id and producer.side == 0:
				queued = true
				sim.time=producer.ready
				sim.finish_production(producer)
				var recruit: Battle.Piece = sim.units[-1]
				assert(recruit.code==id and recruit.max_hp>0 and not recruit.title.is_empty())
				recruit.hp=0
				break
		assert(queued)
	print("  ",f.name,"  ",f.units.size()," troops, ",f.heroes.size()," heroes, ",f.buildings.size()," facilities")
