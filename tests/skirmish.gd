extends SceneTree

const Battle = preload("res://battle.gd")

func _initialize() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/theater.json"))
	var game := Battle.new(data)
	assert(game.mines.size() == 26)
	assert(game.mines[0].gold == 65000)
	assert(game.units.size() == 25)
	for i in 2:
		for p in [game.forge,game.fountain,game.vault,game.origin[1-i]]:
			var path := game.grid.get_id_path(game.cell(game.near(game.origin[i])),game.cell(game.near(p)))
			assert(not path.is_empty(),"A key objective is inaccessible")
	game.next_think = 9999
	for _step in 1250:
		game.tick(0.05)
	assert(game.gold[0] > 500 and game.gold[1] > 500,"Workers did not deliver mined gold")
	print("Passed terrain paths and both economies.")
	var hero := game.owned(0,"ace")[0]
	hero.pos = game.forge
	hero.xp = 700
	game.gold[0]=2200
	game.time=259
	assert(not game.purchase(hero,2))
	game.time=260
	assert(game.purchase(hero,2) and hero.damage==119 and game.gold[0]==0)
	game.spawn_wave()
	assert(game.wave_count==8)
	var enemy := game.owned(2,"wave")[0]
	hero.pos=enemy.pos+Vector2(13,5)
	enemy.hp=1
	var prior_xp:int=hero.xp
	game.strike(hero,enemy)
	assert(game.wave_count==7 and hero.xp>prior_xp and game.gold[0]==23)
	print("Passed wave gold, nearby hero XP, and price/time-gated Forge.")
	for guard in game.owned(2,"golem"):
		guard.hp=0
	var boss := game.owned(2,"boss")[0]
	assert(not game.ward_active())
	boss.hp=1.0
	hero.pos=boss.pos+Vector2(5,8)
	game.strike(hero,boss)
	assert(game.rapier.is_finite())
	hero.pos=game.rapier
	game.tick(0.05)
	assert(game.carrier==hero)
	game.time+=200
	game.tick(0.05)
	assert(game.carrier==hero and game.owned(2,"boss").is_empty())
	hero.hp=0.0
	game.on_death(hero,boss)
	assert(game.carrier==null and game.rapier.is_finite())
	game.time=game.rapier_expiry-0.15
	game.tick(0.05)
	assert(game.owned(2,"boss").is_empty())
	game.tick(0.20)
	assert(game.ward_active() and game.owned(2,"boss").size()==1 and game.owned(2,"golem").size()==4)
	print("Passed Rapier drop, pickup, carrier death and timed reclaim.")
	var second := Battle.new(data)
	var core := second.owned(1,"core")[0]
	second.time=310
	core.hp=200.0
	core.last_hit=309
	second.gold[1]=900
	second.bot()
	assert(second.retreat_used and second.retreat_until>second.time and second.regroup.distance_to(core.pos)>200)
	var workers := second.owned(1,"engineer")
	for worker in workers:
		assert(worker.goal=="move" and not worker.path.is_empty())
		worker.pos=second.regroup+Vector2(30,30)
	second.bot()
	assert(second.owned(1,"core").size()==2 and second.gold[1]==440 and second.retreat_until==0)
	print("Passed AI worker evacuation, genuine routes and paid replacement core.")
	quit()
