'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const [wiki, manga] = require('./providers/anime.cjs');
const {aggregate, normalize} = require('./core/catalog.cjs');

// Minimal projections of the public Wikidata and MangaUpdates responses. No pages or streams.
const snak = value => ({datavalue:{value}});
const claim = (value, qualifiers) => ({mainsnak:snak(value),qualifiers});
const ref = id => claim({id});
const entity = (id, title, claims) => ({id,labels:{en:{value:title}},claims});
const date = (value,precision = 11) => claim({time:`+${value}T00:00:00Z`,precision});
const naruto = entity('Q25929253','Naruto',{
  P31:[ref('Q63952888')], P495:[ref('Q17')], P364:[ref('Q5287')],
  P580:[date('2002-10-00',10)], P582:[date('2007-02-00',10)], P1113:[claim({amount:'+220'})],
  P136:[ref('Q15637293'),ref('Q15712918')], P156:[ref('Q12500134')], P144:[ref('Q26971382')],
  P1476:[claim({text:'NARUTO -ナルト-'})], P8600:[claim('495')], P8729:[claim('20')],
  P942:[claim({id:'Q3939814'},{P3831:[snak({id:'Q55418044'})],P1545:[snak('1')]})],
});
naruto.descriptions = {id:{value:'seri anime Jepang'}};
const comic = entity('Q26971382','Naruto',{
  P31:[ref('Q21198342')], P580:[date('1999-09-21')], P582:[date('2014-11-10')],
  P11149:[claim('7z3yqqk')], P2635:[claim({amount:'+72',unit:'http://www.wikidata.org/entity/Q1238720'})],
});
const details = [naruto,comic,entity('Q12500134','Naruto: Shippūden',{P31:[ref('Q63952888')]}),
  entity('Q3939814','Rocks',{}), entity('Q57174099','Mo Dao Zu Shi',{
    P31:[ref('Q117467240')], P495:[ref('Q148')], P364:[ref('Q727694')], P580:[date('2018-07-09')],
  }), entity('Q837501','Fung Wan',{P31:[ref('Q137644978'),ref('Q137637896')]}),
  entity('Q53461013',"I'm Kuroko",{P31:[ref('Q53460949')]})];
function wikiResponse(raw) {
  const url = new URL(raw);
  const ids = url.searchParams.get('ids').split('|');
  return {entities:Object.fromEntries(details.filter(e => ids.includes(e.id)).map(e => [e.id,e]))};
}
const base = {locale:'id', query:'', sort:'popular', filters:{}, page:1};

test('Indonesian details preserve partial dates, OP credit, source identity and cross-format relations',async () => {
  const ctx = {...base,action:'detail',id:naruto.id,json:wikiResponse};
  const item = normalize(wiki,ctx,await wiki.detail(ctx));
  assert.equal(item.synopsis,'seri anime Jepang');
  assert.equal(item.originalTitle,'NARUTO -ナルト-');
  assert.equal(item.status,'completed');
  assert.equal(item.year,2002);
  assert.equal(item.season,'Fall');
  assert.equal(item.releaseDate,undefined);
  assert.equal(item.episodeCount,220);
  assert.deepEqual(item.themes,['OP1 · Rocks']);
  assert.equal(item.externalIds.tvmaze,'495');
  assert.deepEqual(item.related.map(r => [r.kind,r.relation]),[['anime','sequel'],['manga','basedOn']]);
  assert.equal(item.related[1].chapterCount,undefined,'volume count is not a chapter count');
  assert.equal(item.url,'https://www.wikidata.org/wiki/Q25929253');
  assert.deepEqual(item.sources,[]);
});

test('season counts are sourced, not extrapolated from total episodes; quota errors retain the title',async () => {
  const request = async getSchedule => wiki.detail({...base,id:naruto.id,json:raw => {
    if (new URL(raw).hostname === 'query.wikidata.org') return getSchedule();
    const result = wikiResponse(raw);
    if (result.entities[naruto.id]) result.entities[naruto.id] = {...naruto,claims:{...naruto.claims,P2437:[claim({amount:'+9'})]}};
    return result;
  }});
  const item = await request(() => ({results:{bindings:[{season:{value:'http://www.wikidata.org/entity/Q3729370'},
    number:{value:'1'},count:{value:'25'}}]}}));
  assert.deepEqual(item.seasons,[{number:1,episodeCount:25,url:'https://www.wikidata.org/wiki/Q3729370'}]);
  const limited = await request(() => {throw Object.assign(new Error('rate_limited'),{code:'resource-exhausted'});});
  assert.equal(limited.title,'Naruto');
  assert.deepEqual(limited.seasons,[]);
});

test('regional and release-window search reject other media without requiring a country on a specific regional class',async () => {
  const input = {...base,action:'search',kind:'donghua',sort:'seasonal',filters:{year:2018,season:'Summer',format:'ONA'}};
  const page = await wiki.search({...input,json:raw => {
    if (new URL(raw).hostname !== 'query.wikidata.org') return wikiResponse(raw);
    return {results:{bindings:['Q57174099','Q25929253'].map(id => ({item:{value:`http://www.wikidata.org/entity/${id}`}}))}};
  }});
  const rows = aggregate([normalize(wiki,input,page)],input);
  assert.deepEqual(rows.items.map(i => [i.title,i.language,i.country,i.releaseDate]),[['Mo Dao Zu Shi','zh','CN','2018-07-09']]);
  const manhua = await wiki.detail({...base,id:'Q837501',json:wikiResponse});
  assert.equal(manhua.kind,'manhua','manhua class is sufficient even without a country statement');
});

test('a role credited only on a voice performer is still discoverable through a character filter',async () => {
  const actor = entity('Q241771','Mayumi Tanaka',{});
  const role = entity('Q477948','Monkey D. Luffy',{});
  const title = entity('Q710324','One Piece',{P31:[ref('Q63952888')],P272:[ref('Q730179')],
    P725:[claim({id:actor.id},{P453:[snak({id:role.id})]})]});
  const input = {...base,action:'search',kind:'anime',filters:{character:role.labels.en.value}};
  const result = await wiki.search({...input,json:raw => {
    const url = new URL(raw);
    if (url.hostname === 'query.wikidata.org') return {results:{bindings:[{item:{value:`http://www.wikidata.org/entity/${title.id}`}}]}};
    if (url.searchParams.get('action') === 'wbsearchentities') return {search:[{id:role.id}]};
    const ids = url.searchParams.get('ids').split('|');
    const people = [role,actor,title,entity('Q730179','Toei Animation',{})];
    return {entities:Object.fromEntries(people.filter(e => ids.includes(e.id)).map(e => [e.id,e]))};
  }});
  const {items} = aggregate([normalize(wiki,input,result)],input);
  assert.deepEqual(items[0].voiceActors,[{actor:'Mayumi Tanaka',character:'Monkey D. Luffy'}]);
  assert.deepEqual(items[0].studios,['Toei Animation']);
});

test('chapter ordinals use linked entities and never guess dates or grant offline rights',async () => {
  const ctx = {...base,action:'units',id:'Q482715',json:raw => new URL(raw).hostname === 'query.wikidata.org' ?
    {results:{bindings:[{item:{value:'http://www.wikidata.org/entity/Q53461013'},number:{value:'1'}}]}} : wikiResponse(raw)};
  const {items} = normalize(wiki,ctx,await wiki.units(ctx));
  assert.equal(items[0].number,1);
  assert.equal(items[0].title,"I'm Kuroko");
  assert.equal(items[0].release,null);
  assert.equal(items[0].downloadable,false);
  assert.deepEqual(items[0].pages,[]);
});

const series = {series_id:17360452316,title:'Naruto',type:'Manga',url:'https://www.mangaupdates.com/series/7z3yqqk/naruto',
  year:'1999', image:{url:{original:'https://cdn.mangaupdates.com/image/i140134.png'}}, latest_chapter:700,
  genres:[{genre:'Action'},{genre:'Shounen'}],status:'72 Volumes (Complete)',
  authors:[{type:'Author',name:'Kishimoto Masashi'},{type:'Artist',name:'KISHIMOTO Masashi'}]};

test('MangaUpdates and Wikidata dedupe by base-36 series key; manga and anime stay distinct',async () => {
  const record = await manga.detail({...base,id:String(series.series_id),json:async () => series});
  assert.deepEqual(record.authors,['Kishimoto Masashi']);
  assert.deepEqual(record.artists,['KISHIMOTO Masashi']);
  assert.equal(record.chapterCount,700);
  assert.equal(record.poster,series.image.url.original);
  const input = {...base,action:'search',kind:'all'};
  const results = aggregate([normalize(manga,input,{items:[record]}),normalize(wiki,input,{items:[
    await wiki.detail({...base,id:comic.id,json:wikiResponse}),await wiki.detail({...base,id:naruto.id,json:wikiResponse}),
  ]})],input);
  assert.deepEqual(results.items.map(r => r.kind),['manga','anime']);
  assert.deepEqual(results.items[0].providers.map(p => p.id),['mangaupdates:17360452316','wikianime:Q26971382']);
});

test('published chapter count wins over a later release report; untrusted image and member fields are not exposed',async () => {
  const data = {series_id:15180124327,title:'Solo Leveling',type:'Manhwa',url:'https://www.mangaupdates.com/series/6z1uqw7/solo-leveling',
    status:'200 Chapters + Prologue (Complete)\n15 Volumes (Complete)',latest_chapter:201,
    categories:[{category:'Full Color',votes:1,added_by:1}],image:{url:{original:series.url}}};
  const result = await manga.detail({...base,id:String(data.series_id),json:async () => data});
  assert.equal(result.kind,'manhwa');
  assert.equal(result.chapterCount,200);
  assert.equal(result.status,'completed');
  assert.match(result.format,/Full Color/);
  assert.equal(result.poster,undefined);
  assert.equal(result.categories,undefined);
});

test('release pages omit ranges, unrelated entries and duplicate reports without losing upstream pagination',async () => {
  const release = (chapter, owner = series) => ({record:{chapter, release_date:'2020-12-20', groups:[{}]},metadata:{series:owner}});
  const input = {...base,action:'units',id:String(series.series_id),json:async () => ({total_hits:2153,page:1,per_page:40,
    results:[release('1-7'),release('700'),release('700'),release('699',{...series,series_id:15180124327})]})};
  const page = normalize(manga,input,await manga.units(input));
  assert.equal(page.more,true);
  assert.deepEqual(page.items.map(r => [r.id,r.number,r.url,r.release]),[['chapter-700',700,series.url,'2020-12-20']]);
  assert.deepEqual(page.items[0].pages,[]);
  assert.equal(page.items[0].resolvable,false);
  assert.equal(page.items[0].groups,undefined);
});

test('daily reports join by typed series identity, never by title or by release order',async () => {
  const mangaSeries = {series_id:30535847369,title:'One Punch-Man',type:'Manga',url:'https://www.mangaupdates.com/series/e1096mh/one-punch-man'};
  const report = (series_id,chapter) => ({record:{chapter,release_date:'2026-12-23'},metadata:{series:{series_id}}});
  const page = await manga.search({...base,kind:'manga',sort:'chapters',json:async url =>
    new URL(url).pathname === '/v1/releases/days' ? {results:[report(47955563021,'78'),report(mangaSeries.series_id,'244'),
      report(mangaSeries.series_id,'244')]} : {total_hits:2,page:1,per_page:100,results:[{record:series},{record:mangaSeries}]}});
  assert.deepEqual(page.items.map(r => [r.title,r.latestChapter,r.latestChapterDate]),[['One Punch-Man',244,'2026-12-23']]);
});

test('opaque IDs cannot select arbitrary entities, paths or SPARQL predicates',async () => {
  for (const provider of [wiki,manga]) for (const id of ['Q25929253 . ?s ?p ?o','17360452316/../1','9007199254740992']) {
    await assert.rejects(provider.detail({...base,id}),{code:'not-found'});
    await assert.rejects(provider.units({...base,id}),{code:'not-found'});
  }
});
