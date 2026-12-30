extends "res://ui/quests/panel.gd"

const Profile := preload("res://systems/quests/profile.gd")
const Bag := preload("res://systems/inventory/bag.gd")
const MONTHS := ["Belum diatur", "Januari", "Februari", "Maret", "April", "Mei", "Juni", "Juli", "Agustus", "September", "Oktober", "November", "Desember"]
const TABS := {"profile": "Karakter", "team": "Atur tim", "skills": "Talenta", "style": "Penampilan", "pets": "Sahabat", "home": "Pondok", "mail": "Surat", "collection": "Koleksi", "guide": "Panduan"}
const LINKS := {"inventory": "Peralatan", "quests": "Jurnal misi", "map": "Peta", "social": "Teman", "craft": "Kerajinan", "settings": "Pengaturan"}
const ROOFS := [Color("7399d5"), Color("bb6271"), Color("409d7f"), Color("e6b957"), Color("9170bf")]
var _signature_field: LineEdit
var _day_field: LineEdit
var _month_field: OptionButton
var _error: Label
var _growth: Label
var _harvest: Button
var _second := -1

func _ready() -> void:
	super._ready()
	FlutterBridge.badges_changed.connect(_changed)

func signature(p: Dictionary) -> int:
	if page == "edit":
		return hash(p.get("identity", {}).get("signature")) + hash(p.get("identity", {}).get("birthday"))
	var data := [p.get("journal") != null, p.get("character"), p.get("level"), p.get("appearance"), p.get("identity"), p.get("pet"), p.get("mounted"), p.get("skills")]
	match page:
		"profile", "": data.append_array([p.get("xp"), p.get("equipment"), p.get("discovered"), p.get("name"), FlutterBridge.profile_badges])
		"home": data.append_array([p.get("house"), p.get("plantedAt"), p.get("items"), Profile.near(p, "farm"), Profile.near(p, "house")])
		"style": data.append(p.get("cosmetics"))
		"pets": data.append_array([p.get("pets"), p.get("items")])
		"collection": data.append_array([p.get("collection"), p.get("discovered"), p.get("quests")])
	return hash(data)

func display(p: Dictionary) -> void:
	_growth = null
	_harvest = null
	if page == "":
		page = "profile"
	var unread := 0
	for letter in p.identity.letters:
		if not letter.read:
			unread += 1
	for key in TABS:
		tab(key, TABS[key] + ("  · %d" % unread if key == "mail" and unread > 0 else ""))
	match page:
		"profile": _profile(p)
		"edit": _edit(p)
		"team": _team(p)
		"skills": _skills(p)
		"style": _style(p)
		"pets": _pets(p)
		"home": _home(p)
		"mail": _mail(p, unread)
		"collection": _collection(p)
		"guide": _guide()

func _profile(p: Dictionary) -> void:
	var top := line(body)
	portrait(top, p.appearance, 108)
	var info := section(top)
	var heading := line(info)
	var identity := HFlowContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	identity.add_theme_constant_override("h_separation", 3)
	heading.add_child(identity)
	var title := copy(identity, p.name, Gold, 25)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.custom_minimum_size.x = 96
	for badge in FlutterBridge.profile_badges:
		var art := TextureRect.new()
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.custom_minimum_size = Vector2(22, 22)
		art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		art.texture = badge.texture
		art.tooltip_text = badge.name
		art.accessibility_name = badge.name
		identity.add_child(art)
	action(heading, "Edit profil", select.bind("edit"))
	copy(info, p.identity.signature if p.identity.signature != "" else "Belum ada tanda tangan", Plain)
	copy(info, "UID %s   ·   %s, %s" % [p.identity.uid, C.HEROES[int(p.character)].name, C.HEROES[int(p.character)].role], Muted, 15)
	var next := int(p.level) * 80 + 80
	copy(body, "Level petualang %d   ·   EXP %d / %d   ·   Level dunia %d" % [p.level, p.xp, next, ceili(p.level / 10.0)], Mint)
	meter(body, p.xp, next)
	var birthday: String = p.identity.birthday
	var date := "Belum diatur" if birthday.is_empty() else "%d %s" % [birthday.right(2).to_int(), MONTHS[birthday.left(2).to_int()]]
	copy(body, "Ulang tahun: %s   ·   %d / %d wilayah" % [date, p.discovered.size(), C.REGIONS.size()], Muted)
	body.add_child(HSeparator.new())
	var stats: Dictionary = Bag.stats(p)
	copy(body, "Serangan %d   ·   Pertahanan %d   ·   Kritis %d%%" % [stats.attack, stats.defense, roundi(stats.crit * 100.0)])
	copy(body, "HP maks. %d   ·   Stamina maks. %d   ·   Pemulihan %d/detik" % [stats.maxHp, stats.maxStamina, stats.regen])
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	body.add_child(grid)
	for key in LINKS:
		action(grid, LINKS[key], GameManager.show_page.bind(key)).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not p.identity.friends.is_empty():
		copy(body, "Teman dari jurnal lama", Gold, 20)
		copy(body, "Daftar ini tersimpan di perangkat. Temui mereka di dunia baru untuk mengirim undangan.", Muted)
		for id in p.identity.friends:
			copy(body, "Luma %s   ·   %s" % [id.left(6).to_upper(), id])

func _edit(p: Dictionary) -> void:
	copy(body, "Edit profil", Gold, 24)
	copy(body, "Tanda tangan   ·   maksimal 64 karakter", Muted)
	_signature_field = LineEdit.new()
	_signature_field.max_length = 64
	_signature_field.accessibility_name = "Tanda tangan"
	_signature_field.text = p.identity.signature
	_signature_field.custom_minimum_size.y = 48
	body.add_child(_signature_field)
	copy(body, "Ulang tahun", Gold, 20)
	var row := line(body)
	_day_field = LineEdit.new()
	_day_field.max_length = 2
	_day_field.accessibility_name = "Tanggal lahir"
	_day_field.placeholder_text = "Tanggal"
	_day_field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_day_field.custom_minimum_size = Vector2(120, 48)
	row.add_child(_day_field)
	_month_field = OptionButton.new()
	_month_field.accessibility_name = "Bulan lahir"
	_month_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_month_field)
	for month in MONTHS:
		_month_field.add_item(month)
	var saved: String = p.identity.birthday
	if saved != "":
		_day_field.text = saved.right(2)
		_month_field.select(saved.left(2).to_int())
	copy(body, "Hanya tanggal dan bulan yang disimpan dalam jurnal Nova World.", Muted)
	_error = copy(body, "", Color("ffb2a1"))
	var controls := line(body)
	action(controls, "Simpan profil", _save)
	action(controls, "Batal", select.bind("profile"))

func _save() -> void:
	var month := _month_field.selected
	var day := _day_field.text.to_int()
	var birthday := ""
	if month > 0:
		if not _day_field.text.is_valid_int() or day < 1 or day > Profile.MONTH_DAYS[month - 1]:
			_error.text = "Pilih tanggal yang benar untuk bulan %s." % MONTHS[month]
			return
		birthday = "%02d-%02d" % [month, day]
	GameManager.act("profile.edit", {"signature": _signature_field.text, "birthday": birthday})
	select("profile")

func _team(p: Dictionary) -> void:
	copy(body, "Tim pengelana", Gold, 24)
	copy(body, "HP dan stamina digunakan bersama. Setiap pengelana menyimpan penampilan dan perlengkapannya sendiri.", Muted)
	for i in C.HEROES.size():
		var hero: Dictionary = C.HEROES[i]
		body.add_child(HSeparator.new())
		var row := line(body)
		portrait(row, p.appearance if p.character == i else p.identity.outfits[i], 72)
		var text := section(row)
		copy(text, "%s   ·   %s" % [hero.name, hero.role], Mint if p.character == i else Gold, 20)
		copy(text, hero.bonus)
		if p.character == i:
			action(row, "Penampilan", select.bind("style"))
		else:
			action(row, "Pilih", GameManager.act.bind("profile.hero", {"index": i}))
	action(body, "Atur perlengkapan", GameManager.show_page.bind("inventory"))

func _skills(p: Dictionary) -> void:
	var points := Profile.points(p)
	copy(body, "Talenta   ·   %d poin" % points, Gold, 24)
	copy(body, "Naik satu level untuk memperoleh satu poin talenta.", Muted)
	for id in C.SKILLS:
		var skill: Dictionary = C.SKILLS[id]
		if not skill.has("requires"):
			body.add_child(HSeparator.new())
			copy(body, {"blade": "Serangan", "ward": "Pertahanan", "stride": "Stamina"}[id], Gold, 20)
		var row := line(body)
		var text := section(row)
		copy(text, "%s   ·   %s" % [skill.name, skill.detail], Mint if id in p.skills else Plain)
		var locked: bool = skill.has("requires") and skill.requires not in p.skills
		if locked:
			copy(text, "Perlu %s" % C.SKILLS[skill.requires].name, Muted, 15)
		var label := "Dikuasai" if id in p.skills else "Pelajari · 1 poin"
		action(row, label, GameManager.act.bind("profile.skill", {"id": id}), id in p.skills or points == 0 or locked)

func _swatch(parent: Control, color: Color) -> void:
	var square := ColorRect.new()
	square.custom_minimum_size = Vector2(23, 23)
	square.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	square.color = color
	parent.add_child(square)

func _style(p: Dictionary) -> void:
	var row := line(body)
	portrait(row, p.appearance, 96)
	var text := section(row)
	copy(text, "Penampilan %s" % C.HEROES[int(p.character)].name, Gold, 24)
	copy(text, "Pilih warna untuk langsung memakainya.", Muted)
	var palettes := {"hair": Art.HAIR, "coat": Art.COAT, "skin": Art.SKIN}
	for key in C.STYLES:
		var style: Dictionary = C.STYLES[key]
		var options := line(body)
		var active := int(p.appearance[key])
		_swatch(options, Color(palettes[key][active]))
		copy(options, style.name)
		var menu := OptionButton.new()
		menu.accessibility_name = style.name
		menu.custom_minimum_size = Vector2(210, 48)
		options.add_child(menu)
		for label in style.colors:
			menu.add_item(label)
		menu.select(active)
		menu.item_selected.connect(_color.bind(key))
	body.add_child(HSeparator.new())
	copy(body, "Efek musim", Gold, 20)
	if p.cosmetics.is_empty():
		copy(body, "Capai level 4 di Jalur musim untuk membuka efek gratis.", Muted)
	for id in [""] + p.cosmetics:
		var choice := line(body)
		copy(choice, C.COSMETICS.get(id, "Tanpa efek"))
		var active: bool = id == p.appearance.cosmetic
		action(choice, "Dipakai" if active else "Pakai", GameManager.act.bind("profile.style", {"id": "cosmetic", "value": id}), active)

func _color(value: int, id: String) -> void:
	GameManager.act("profile.style", {"id": id, "value": value})

func _pets(p: Dictionary) -> void:
	copy(body, "Sahabat perjalanan", Gold, 24)
	copy(body, "%d emas   ·   %d kristal" % [p.items.get("gold", 0), p.items.get("crystal", 0)], Mint)
	for id in C.PETS:
		var pet: Dictionary = C.PETS[id]
		body.add_child(HSeparator.new())
		var row := line(body)
		var text := section(row)
		copy(text, pet.name, Mint if p.pet == id else Gold, 20)
		copy(text, pet.detail)
		var label := "Istirahatkan" if id == p.pet else "Panggil" if id in p.pets else "Beli · %d emas" % pet.price
		action(row, label, GameManager.act.bind("profile.pet", {"id": id}))
	body.add_child(HSeparator.new())
	var mount := line(body)
	var info := section(mount)
	copy(info, "Selene", Mint if p.mounted else Gold, 20)
	copy(info, "Rusa bintang · Berlari lebih cepat di daratan.")
	var saddle := int(p.items.get("saddle", 0)) > 0
	var label := "Turun" if p.mounted else "Tunggangi" if saddle else "Pelana · 30 kristal"
	action(mount, label, GameManager.act.bind("profile.mount"))

func _home(p: Dictionary) -> void:
	copy(body, "Pondok Aira", Gold, 24)
	copy(body, "Kebun di (-34, -56)   ·   Atap di (-37, -62)   ·   Dunia publik", Muted)
	var near_farm := Profile.near(p, "farm")
	var near_house := Profile.near(p, "house")
	if not near_farm or not near_house:
		action(body, "Lihat peta", GameManager.show_page.bind("map"))
	copy(body, "Kebun   ·   %d benih" % p.items.get("seed", 0), Gold, 20)
	if p.plantedAt > 0:
		_growth = copy(body, "", Mint)
		_harvest = action(body, "Panen 2 labu · 15 EXP", GameManager.act.bind("profile.harvest"), true)
		_second = -1
		_process(0)
	else:
		copy(body, "Labu mentari siap dipanen dalam 90 detik.", Muted)
		action(body, "Tanam labu · 1 benih", GameManager.act.bind("profile.plant"), not near_farm)
	body.add_child(HSeparator.new())
	copy(body, "Warna atap   ·   %d kristal" % p.items.get("crystal", 0), Gold, 20)
	for i in C.ROOFS.size():
		var row := line(body)
		_swatch(row, ROOFS[i])
		copy(row, C.ROOFS[i])
		var owned: bool = i == 0 or "roof:%d" % i in p.collection
		var label := "Terpasang" if i == p.house else "Pasang" if owned else "Beli · 15 kristal"
		action(row, label, GameManager.act.bind("profile.roof", {"index": i}), not near_house or i == p.house)

func _process(_delta: float) -> void:
	if not is_instance_valid(_growth):
		return
	var p: Dictionary = GameManager.player
	var left := maxi(0, ceili(p.plantedAt / 1000.0 + 90.0 - GameManager.now()))
	if _second != left:
		_second = left
		_growth.text = "Labu siap dipanen." if left == 0 else "Panen dalam %d detik." % left
		_harvest.disabled = left > 0 or not Profile.near(p, "farm")

func _mail(p: Dictionary, unread: int) -> void:
	var row := line(body)
	copy(row, "Surat   ·   %d belum dibaca" % unread, Gold, 22)
	action(row, "Tandai semua dibaca", GameManager.act.bind("profile.read", {"id": "all"}), unread == 0)
	if p.identity.letters.is_empty():
		copy(body, "Belum ada surat.", Muted)
	for i in p.identity.letters.size():
		var letter: Dictionary = p.identity.letters[i]
		body.add_child(HSeparator.new())
		var entry := line(body)
		var text := section(entry)
		copy(text, letter.title, Muted if letter.read else Mint, 20)
		copy(text, letter.detail, Muted if letter.read else Plain)
		if not letter.read:
			action(entry, "Baca", GameManager.act.bind("profile.read", {"index": i, "title": letter.title}))

func _collection(p: Dictionary) -> void:
	copy(body, "Prestasi", Gold, 24)
	for id in C.MISSIONS:
		if C.MISSIONS[id].category != "Prestasi":
			continue
		var q := Q.mission(p, id)
		var row := line(body)
		var text := section(row)
		copy(text, "%s   ·   %d/%d" % [q.title, q.progress, q.goal])
		meter(text, q.progress, q.goal)
		if q.ready:
			action(row, "Jurnal misi", GameManager.show_page.bind("quests"))
		elif not q.claimed:
			action(row, "Dilacak" if p.tracked == id else "Lacak", GameManager.act.bind("quest.track", {"id": id}), p.tracked == id)
	copy(body, "Atlas Nova   ·   %d/%d" % [p.discovered.size(), C.REGIONS.size()], Gold, 22)
	var names := PackedStringArray()
	for id in C.REGIONS:
		if id in p.discovered:
			names.append(C.REGIONS[id].name)
	copy(body, "   ·   ".join(names), Muted)
	action(body, "Buka peta", GameManager.show_page.bind("map"))
	copy(body, "Catatan perjalanan", Gold, 22)
	var catalog: Dictionary = Bag.catalog()
	names.clear()
	for id in p.collection:
		if id == "relic":
			names.append("Prasasti Lazuardi")
		elif catalog.has(id) and not C.GEAR.has(id):
			names.append(catalog[id].name)
	copy(body, "   ·   ".join(names) if not names.is_empty() else "Belum ada temuan.", Muted)
	var found := 0
	var gear := PackedStringArray()
	for id in C.GEAR:
		var owned: bool = id in p.collection
		if owned:
			found += 1
		gear.append(C.GEAR[id] + ("   ·   Ditemukan" if owned else "   ·   Belum ditemukan"))
	copy(body, "Peralatan   ·   %d/%d" % [found, C.GEAR.size()], Gold, 22)
	copy(body, "\n".join(gear), Muted)

func _guide() -> void:
	copy(body, "Berjalan mengikuti cahaya", Gold, 24)
	copy(body, "Temui Sora di jalan utara Padang Luma. Buka Jurnal misi untuk mengambil hadiah atau memilih tujuan lain.")
	var guide := {
		"Interaksi": "Dekati warga dan sumber daya. Ajak Ren bicara di Kota Aurelia setelah mengumpulkan lima serpih untuk Sora.",
		"Jurnal sesi": "Pilih sesi di Jurnal misi. Sesi harian memberi bonus untuk tiga kegiatan berbeda; sesi singkat berlangsung 5, 10, atau 15 menit.",
		"Tim": "Pilih pengelana di Atur tim. Pelajari talenta saat naik level, lalu pilih sahabat pendamping.",
		"Kebun": "Di dunia publik, kunjungi kebun Pondok Aira. Tanam satu benih dan kembali setelah 90 detik untuk memanen dua labu.",
		"Jalur musim": "Misi harian, mingguan, dan kisah musim memberi poin dan segel. Tukar 45 segel untuk sebuah peti langka sebelum musim berganti.",
	}
	for title in guide:
		copy(body, title, Gold, 20)
		copy(body, guide[title], Muted)
	action(body, "Jurnal misi", GameManager.show_page.bind("quests"))
