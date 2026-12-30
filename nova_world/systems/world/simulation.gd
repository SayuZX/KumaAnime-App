extends RefCounted

const Bag = preload("res://systems/inventory/bag.gd")
const Crafting = preload("res://systems/crafting/crafting.gd")
const Battle = preload("res://systems/combat/battle.gd")
const Guild = preload("res://systems/guild/guild.gd")
const Clans = preload("res://systems/clan/clans.gd")
const Link = preload("res://systems/clan/link.gd")
const Construction = preload("res://systems/building/construction.gd")
const Realms = preload("res://systems/world/realms.gd")
const Terrain = preload("res://systems/terrain/terrain.gd")
const Travel = preload("res://systems/navigation/travel.gd")
const Quests = preload("res://systems/quests/quests.gd")
const Harvest = preload("res://systems/gathering/harvest.gd")
const Field = preload("res://systems/world/field.gd")
const Exchange = preload("res://systems/economy/exchange.gd")
const Social = preload("res://systems/multiplayer/social.gd")
const Schema = preload("res://systems/world/save_schema.gd")
const CameraPrefs = preload("res://systems/camera/preferences.gd")

signal impact(world_id: String, info: Dictionary)
signal award(uid: String, info: Dictionary)
var data: Dictionary
var terrains := {}
var _second := -1
var _active := {}

func _init(state: Dictionary) -> void:
	data = state
	data.present = {}

func terrain(w: Dictionary) -> RefCounted:
	if not terrains.has(w.id) or terrains[w.id].radius != int(w.radius):
		var ground := Terrain.new(w)
		ground.sync_buildings(w.buildings)
		terrains[w.id] = ground
	return terrains[w.id]

func attach(uid: String, name: String, calendar: Dictionary, now: float) -> void:
	if not data.players.has(uid):
		data.players[uid] = Schema.player(uid, name)
	var p: Dictionary = data.players[uid]
	if not calendar.is_empty():
		p.calendar = calendar
	var w: Dictionary = data.worlds[p.world]
	if not Realms.allowed(data, p, w, "visit"):
		w = data.worlds.public
		Realms.arrive(p, w)
	p.y = maxf(p.y, terrain(w).height(p.x,p.z) + 0.1)
	p.erase("pose_at")
	p.erase("stride")
	data.present[uid] = true
	_event(p,w,"login","",1,now)
	_tick_player(p,w,now)

func detach(uid: String) -> void:
	data.present.erase(uid)

# Transient facts travel only to the local persistence adapter, never over the
# player socket. The snapshot's compare-and-swap also commits these deltas.
func _fact(p: Dictionary, metric: String, amount := 1) -> void:
	if not data.get("dedicated", false): return
	var facts: Dictionary = data.get_or_add("badgeChanges", {}).get_or_add(p.uid, {})
	facts[metric] = int(facts.get(metric, 0)) + amount

func _event(p: Dictionary, w: Dictionary, event: String, target: String, count: int, now: float) -> void:
	Quests.event(data, p, w, event, target, count, now)
	if data.get("dedicated", false):
		match event:
			"explore":
				var facts: Dictionary = data.get_or_add("badgeChanges", {}).get_or_add(p.uid, {})
				facts.get_or_add("regions", []).append(target)
			"kill": _fact(p, "worldBattles")
			"boss": _fact(p, "worldBoss")
			"dungeon": _fact(p, "worldDungeon")
			"build": _fact(p, "worldBuildings", count)
			"material":
				if target in ["chest", "rareChest"]: _fact(p, "worldChests")
	Guild.event(data, p, w, "gather" if event == "material" else event, target, count, now)

func _cooperate(p: Dictionary, w: Dictionary, target: String, now: float) -> void:
	for id in data.present:
		var other: Dictionary = data.players[id]
		if id != p.uid and Social.close(p, other, 20.0) and ((p.party != "" and p.party == other.party) or (p.clan != "" and p.clan == other.clan)):
			_event(other,w,"coop",target,1,now)
			_event(p,w,"coop",target,1,now)
			if target == "gather":
				other.xp += 3
			elif target == "kill":
				other.xp += 12

func _level(p: Dictionary) -> void:
	var before := int(p.level)
	while p.level < 100 and p.xp >= p.level * 80 + 80:
		p.xp -= p.level * 80 + 80
		p.level += 1
		p.skillPoints += 1
	if p.level > before:
		award.emit(p.uid, {"type":"achievement", "id":"level", "level":p.level})

func apply(uid: String, op: String, args: Dictionary, now: float) -> String:
	if not data.present.has(uid):
		return "Pemain tidak terhubung."
	var p: Dictionary = data.players[uid]
	var w: Dictionary = data.worlds[p.world]
	if not Realms.allowed(data, p, w, "visit"):
		Realms.arrive(p, data.worlds.public)
		return "Akses ke dunia ini telah dicabut."
	if op == "pose":
		return "" if Travel.motion(p,w,terrain(w),args,now) else "Posisi disesuaikan."
	if p.hp <= 0 and op != "settings":
		return "Tunggu hingga pulih."
	if op in ["realm.travel", "realm.spawn", "realm.create", "quest.start"] and Travel.busy(p,w,now):
		return "Akhiri pertempuran terlebih dahulu."
	if op == "quest.start" and args.get("id") in ["dungeon", "raid"] and not p.get("adventurer",{}).get("dungeon",false):
		return "Daftarkan diri di Balai Pengelana sebelum memasuki dungeon."
	var removed_kind: String = w.buildings.get(args.get("id", ""),{}).get("kind","") if op == "build.dismantle" else ""
	var prior: String = p.clan
	var inviter: String = p.get("clanInvites", {}).get(args.get("id"), {}).get("by", "") if op == "clan.answer" else ""
	var error := _dispatch(p,w,op,args,now)
	if not error.is_empty():
		return error
	if op.begins_with("clan.") or op == "guild.found":
		Link.record(data, p, prior, op, args, inviter)
	elif not prior.is_empty() and ((w.owner == prior and (op.begins_with("build.") or op == "gather"))
			or (op.begins_with("realm.") and (w.owner == prior or data.worlds[p.world].owner == prior))
			or op.begins_with("market.")):
		Link.mark(data, data.clans[prior], uid)
	if op in ["build.place", "build.move", "build.paste", "build.dismantle", "realm.restore"] and terrains.has(w.id):
		terrains[w.id].sync_buildings(w.buildings)
	match op:
		"guild.npc": _event(p,w,"npc",str(args.get("id", "")),1,now)
		"realm.harvest":
			_event(p,w,"harvest","crop" if w.buildings[args.id].kind == "farmPlot" else "feather",1,now)
		"clan.expand": terrains.erase(data.clans[p.clan].world)
		"realm.expand": terrains.erase(w.id)
		"build.dismantle": _event(p,w,"destroy",removed_kind,1,now)
		"build.paste": _event(p,w,"build","blueprint",p.blueprints[args.name].size(),now)
		"build.place":
			_event(p,w,"build",str(args.get("kind", "")),1,now)
			_cooperate(p,w,"build",now)
		"bag.dig": _fact(p, "worldChests")
		"bag.use":
			if args.get("id") == "notes": p.xp += 140
		"quest.start":
			if args.get("id") in ["raid", "dungeon"]:
				Realms.arrive(p, data.worlds.dungeon)
			elif args.get("id") == "survival":
				Realms.arrive(p, data.worlds.public)
				Travel.warp(p,terrain(data.worlds.public),Travel.atlas.regions.forest)
		"quest.claim", "guild.claim":
			if op == "guild.claim":
				_fact(p, "worldQuests")
				if Guild.JOBS[args.id].event in ["kill", "dungeon"]: _fact(p, "worldCombatQuests")
			else:
				for id in args.ids:
					if not Quests.Catalog.MISSIONS.has(id): continue
					_fact(p, "worldQuests")
					if Quests.Catalog.MISSIONS[id].type in ["kill", "dungeon", "raid", "boss"]:
						_fact(p, "worldCombatQuests")
			award.emit(p.uid, {"type":"quest_reward", "ids":args.get("ids", [args.get("id", "")])})
	if p.world != w.id:
		p.navigation = {}
		p.erase("pose_at")
		p.erase("stride")
	_level(p)
	return ""

func _dispatch(p: Dictionary, w: Dictionary, op: String, a: Dictionary, now: float) -> String:
	match op.get_slice(".",0):
		"gather":
			if op != "gather": return "Aksi tidak dikenal."
			var result := Harvest.collect(data,p,w,terrain(w),a.get("id"),now)
			if result.has("error"): return result.error
			_event(p,w,"fish" if result.item == "fish" else "material",result.item,result.amount,now)
			_cooperate(p,w,"gather",now)
			award.emit(p.uid, {"type":"loot", "item":result.item, "count":result.amount})
			return ""
		"landmark":
			if w.id != "public": return "Di luar Aurelia."
			var point := Travel.nearby(p,Travel.atlas.locations)
			if point.is_empty() or point.id not in ["relic", "chest"]: return "Dekati peti atau prasasti."
			var had_chest: bool = p.get("chestOpened", false)
			_event(p,w,"treasure" if point.id == "chest" else "relic",point.id,1,now)
			if point.id == "chest" and not had_chest and p.chestOpened: _fact(p, "worldChests")
			return ""
		"settings":
			for key in a:
				if not Schema.DEFAULTS.has(key) or typeof(a[key]) != typeof(Schema.DEFAULTS[key]):
					return "Pengaturan tidak valid."
			if a.has("camera"): a.camera = CameraPrefs.clean(a.camera)
			if a.has("hud"):
				for key in a.hud:
					if key in ["floating","idle"]:
						if not a.hud[key] is bool: return "Kontrol tidak valid."
					elif typeof(a.hud[key]) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(a.hud[key]):
						return "Kontrol tidak valid."
			p.settings.merge(a,true)
			return ""
		"field": return Field.apply(data,p,w,op,a,now)
		"bag": return Bag.apply(data,p,w,op,a,now)
		"craft": return Crafting.apply(data,p,w,op,a,now)
		"build": return Construction.apply(data,p,w,op,a,now)
		"realm": return Realms.apply(data,p,w,op,a,now)
		"guild": return Guild.apply(data,p,w,op,a,now)
		"clan": return Clans.apply(data,p,w,op,a,now)
		"combat": return Battle.apply(data,p,w,op,a,now)
		"quest", "profile": return Quests.apply(data,p,w,op,a,now)
		"trade", "market": return Exchange.apply(data,p,w,op,a,now)
		"social": return Social.apply(data,p,w,op,a,now)
		"travel", "pin": return Travel.apply(p,w,terrain(w),op,a,now)
	return "Aksi tidak dikenal."

func _tick_player(p: Dictionary, w: Dictionary, now: float) -> bool:
	var changed := false
	for system in [Bag, Crafting, Guild, Clans, Quests]:
		if system.tick(data,p,w,now):
			changed = true
	for row in p.get("craftEvents", []):
		_event(p,w,"craft",row.target,row.count,now)
		_fact(p, "worldCrafts", int(float(row.count) / float(Crafting.recipes()[row.target].amount)))
		p.xp += 12 * int(row.count)
		award.emit(p.uid, {"type":"loot", "item":row.target, "count":row.count})
		changed = true
	p.erase("craftEvents")
	if w.kind == "public":
		var region: String = terrain(w).biome(p.x,p.z)
		if Travel.atlas.regions.has(region) and p.get("region") != region:
			p.region = region
			_event(p,w,"explore",region,1,now)
			changed = true
	_level(p)
	return changed

func _combat_event(w: Dictionary, hit: Dictionary, now: float) -> void:
	var uid = hit.get("uid")
	if data.players.has(uid):
		var p: Dictionary = data.players[uid]
		if hit.has("kill"):
			var species: String = hit.kill
			_event(p,w,"kill",species,1,now)
			_cooperate(p,w,"kill",now)
			p.xp += 125 if hit.get("rank") == "boss" else 45 if hit.get("rank") == "elite" else 18
			if w.kind == "event" and hit.get("rank") in ["elite","boss"]:
				_event(p,w,"world",species,1,now)
			if species in ["dragon", "boss"]:
				_event(p,w,"boss",species,1,now)
				_event(p,w,"raid" if p.get("session") is Dictionary and p.session.type == "raid" else "dungeon",species,1,now)
			_level(p)
		if hit.get("death", false): _event(p,w,"death","",1,now)
	impact.emit(w.id, hit)

# Only occupied instances run AI. Production and respawn use absolute deadlines.
func step(dt: float, now: float, simulate_battle := true) -> bool:
	var tick := _second != floori(now)
	var changed := false
	if tick:
		_second = floori(now)
		changed = Exchange.expire(data,now)
	_active.clear()
	for id in data.present:
		var p: Dictionary = data.players[id]
		var w: Dictionary = data.worlds[p.world]
		if tick and not Realms.allowed(data,p,w,"visit"):
			w = data.worlds.public
			Realms.arrive(p,w)
			changed = true
		_active.get_or_add(p.world, []).append(p)
		if tick and _tick_player(p,w,now): changed = true
	for id in _active:
		var w: Dictionary = data.worlds[id]
		if tick:
			if Field.tick(w,now): changed = true
			var active_player: Dictionary = _active[id][0]
			if Realms.tick(data,active_player,w,now): changed = true
			if Construction.tick(data,active_player,w,now): changed = true
			for key in w.depleted.keys():
				if now >= w.depleted[key]:
					w.depleted.erase(key)
					changed = true
		if not simulate_battle: continue
		for hit in Battle.step(data,w,_active[id],dt,now,terrain(w)):
			_combat_event(w,hit,now)
			if hit.has("kill") or hit.get("death",false) or hit.get("respawn",false): changed = true
	if tick:
		for id in terrains.keys():
			if not _active.has(id): terrains.erase(id)
	return changed
