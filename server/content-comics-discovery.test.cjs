'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const [pepper, commons, letsread] = require('./content_engine/providers/comics.cjs');
const [wiki, manga] = require('./content_engine/providers/anime.cjs');
const {aggregate, normalize, parseInput} = require('./content_engine/core/catalog.cjs');

const master = '0812a9c7-52d9-4170-bc96-61fb113d0592';
const id = 'bb36daf2-262b-48e9-82a1-3b747b197255';
const bucket = 'https://storage.googleapis.com/lets-read-asia';
const cover = `${bucket}/assets/images/aa7b92c3-049d-4932-b036-9f697b4bb570.png`;
const pageOne = `${bucket}/${master}/Images/p-3.jpg`;
const pageTwo = `${bucket}/${master}/Images/p-4.jpg`;
function edition() {
  return {id, masterBookId:master, status:'SUCCESS', name:'Jadwal Momo', language:{languageISOCode:'ind'},
    languageId:'6260074016145408', countryOfOrigin:'Cambodia', license:'CC-BY-4.0',
    masterBookMetaData:{license:'CC-BY-4.0',title:'ពេលវេលារបស់មូមូ'},
    tags:[{name:'Adventure'}], coverImageUrl:cover.replace('https:', 'http:'),
    collaboratorsByRole:{AUTHOR:[{name:'Komar Rien Komar Cheh'}],ILLUSTRATOR:[{name:'Seat Sopheap'}]},
    contributingUsers:['Yosafat Barona Valentino','Dhita Hapsarani'],totalPages:2,
    pages:[{bookId:id,pageNum:2,imageUrl:pageTwo,deleted:false,extractedLongContentValue:'Halaman <em>kedua</em>.'},
      {bookId:id,pageNum:1,imageUrl:pageOne,deleted:false,extractedLongContentValue:'Momo &amp; teman.<br/>Pagi!'}]};
}
function bookContext(data = edition()) {
  return {...parseInput({action:'resolve',locale:'id',id:`letsread:${master}`,unitId:'1'}),
    async json(url) {
      if (url.endsWith(master)) return data;
      throw Object.assign(new Error('Unavailable'), {code:'unavailable'});
    }};
}

test('Let’s Read keeps translation attribution, source order and cover alignment for offline use', async () => {
  const ctx = bookContext();
  const unit = normalize(letsread,ctx,await letsread.resolve(ctx));
  assert.deepEqual(unit.pages,[cover,pageOne,pageTwo]);
  assert.deepEqual(unit.pageCaptions,['','Momo & teman.\nPagi!','Halaman kedua.']);
  assert.equal(unit.pageCount,3);
  assert.equal(unit.downloadable,true);
  assert.match(unit.license,/Komar Rien Komar Cheh.*Seat Sopheap.*Yosafat Barona Valentino.*Dhita Hapsarani.*CC BY 4\.0/);
  const detailCtx = {...ctx,action:'detail'};
  const item = normalize(letsread,detailCtx,await letsread.detail(detailCtx));
  assert.equal(item.languageCode,'id');
  assert.equal(item.countryCode,'KH');
  assert.equal(item.units[0].pageCount,unit.pages.length);
  assert.equal(item.units[0].pageCaptions,undefined);
  assert.deepEqual(item.units[0].pages,[]);
});

test('withdrawn, non-commercial, changed or incomplete originals and translations never grant pages', async () => {
  for (const mutate of [
    row => {row.license='CC-BY-NC-4.0';}, row => {row.masterBookMetaData.license='CC-BY-NC-4.0';},
    row => {row.id=master;}, row => {row.status='REMOVED';}, row => {row.language.languageISOCode='eng';},
    row => {row.contributingUsers=[];}, row => {row.pages[1].pageNum=2;}, row => {row.pages.pop();},
    row => {row.pages[0].bookId=master;}, row => {row.pages[1].deleted=true;},
    row => {row.pages[0].imageUrl=`${bucket}/unrelated/Images/p.jpg`;},
    row => {row.pages[0].imageUrl=pageTwo.replace('lets-read-asia','other-bucket');},
    row => {row.pages[0].extractedLongContentValue='x'.repeat(2001);},
  ]) {
    const data = edition();
    mutate(data);
    await assert.rejects(letsread.resolve(bookContext(data)),err => ['permission-denied','failed-precondition'].includes(err.code));
  }
  await assert.rejects(letsread.resolve({...bookContext(),id:'../other'}),{code:'not-found'});
  await assert.rejects(letsread.resolve({...bookContext(),unitId:'2'}),{code:'not-found'});
});

test('one unavailable edition does not suppress Indonesian language search or mislabel its country', async () => {
  const input = parseInput({action:'search',kind:'comic',query:'Momo',filters:{language:'id'}});
  const page = await letsread.search({...input,json:bookContext().json});
  assert.deepEqual(aggregate([normalize(letsread,input,page)],input).items.map(x=>x.title),['Jadwal Momo']);
  assert.deepEqual((await letsread.search({...input,filters:{country:'ID'}})).items,[]);
});

const rempahFile = 'Awalnya_karena_Rempah.pdf';
const thumb = `https://thumb.wikimedia.org/wikipedia/commons/thumb/3/3b/${rempahFile}/page1-960px-${rempahFile}.jpg`;
function rempahContext() {
  const info = {descriptionurl:`https://commons.wikimedia.org/wiki/File:${rempahFile}`,
    sha1:'49dc85c291223925ac7d5f974a6aaecf76d0f6e1',pagecount:23,thumburl:thumb,
    extmetadata:{License:{value:'pd'},LicenseShortName:{value:'Public domain'},Copyrighted:{value:'False'},Restrictions:{value:''}}};
  const page = {ns:6,pageid:163274651,templates:[{title:'Template:PD-IDGov'}],imageinfo:[info]};
  return {info,page,ctx:{...parseInput({action:'resolve',locale:'id',id:'commonsmanga:awalnya-karena-rempah',unitId:'1'}),
    async json(){return {query:{pages:[page]}};}}};
}
test('Indonesian government comic is one complete PDF, not a single image or 23 chapters',async () => {
  const {ctx,info,page} = rempahContext();
  const input = parseInput({action:'search',kind:'comic',locale:'id',query:'Aji Prasetyo',filters:{country:'ID'}});
  const raw = await commons.search({...input,json:ctx.json});
  const [book] = aggregate([normalize(commons,input,raw)],input).items;
  assert.equal(book.id,'commonsmanga:awalnya-karena-rempah');
  assert.equal(book.languageCode,'id');
  assert.equal(book.chapterCount,1);
  const unit = normalize(commons,ctx,await commons.resolve(ctx));
  assert.equal(unit.pages.length,23);
  assert.equal(unit.pages.at(-1),thumb.replace('page1-', 'page23-'));
  assert.equal(unit.downloadable,true);
  info.thumburl=thumb.replaceAll(rempahFile,'Unrelated.pdf');
  await assert.rejects(commons.resolve(ctx),{code:'permission-denied'});
  info.thumburl=thumb;
  page.templates=[];
  await assert.rejects(commons.resolve(ctx),{code:'permission-denied'});
});

const sarimin = {series_id:36745414613,title:'Tales of Sarimin the Jinn',type:'Indonesian',
  url:'https://www.mangaupdates.com/series/gvp9rdh/tales-of-sarimin-the-jinn',year:'2018',
  status:'130 Chapters + Prologue (Ongoing)\nSeason 1: 57 Chapters (Complete)',latest_chapter:97,
  bayesian_rating:6.15,rating_votes:2,genres:[{genre:'Adventure'}]};
test('domestic MangaUpdates metadata supports localized aliases and distinguishes series from finished seasons',async () => {
  const input = parseInput({action:'search',kind:'comic',locale:'id',query:'Sarimin',filters:{country:'ID'}});
  const raw = await manga.search({...input,json:async (url,options)=>{
    const body = JSON.parse(options.body);
    assert.deepEqual(body.type,['Indonesian']);
    return {total_hits:1,page:1,per_page:25,results:[{record:sarimin,hit_title:'Sarimin'}]};
  }});
  const [item] = aggregate([normalize(manga,input,raw)],input).items;
  assert.equal(item.id,`mangaupdates:${sarimin.series_id}`);
  assert.equal(item.languageCode,'id');
  assert.equal(item.status,'ongoing');
  assert.equal(item.ratingSource,'MangaUpdates');
  assert.equal(item.chapterCount,130);
  assert.equal(item.playable,false);
  assert.equal(item.downloadable,false);
  assert.equal(item.resolvable,false);
});

test('follow refresh uses dated reports for the selected series, never season totals or metadata edits',async () => {
  const report = (chapter,release_date,series=sarimin) => ({record:{chapter,release_date},metadata:{series}});
  const ctx = parseInput({action:'detail',id:`mangaupdates:${sarimin.series_id}`,refresh:true});
  const detail = normalize(manga,ctx,await manga.detail({...ctx,json:async url => {
    if (url.endsWith('/releases/search')) return {page:1,per_page:40,total_hits:4,results:[
      report('98','2026-10-03',{...sarimin,series_id:1234}),report('96','2025-04-20'),
      report('97','2025-04-20'),report('12-23','2026-10-02')]};
    return {...sarimin,last_updated:{as_rfc3339:'2026-11-23T16:47:48-08:00'}};
  }}));
  assert.equal(detail.latestChapter,97);
  assert.equal(detail.latestChapterDate,'2025-04-20');
  assert.equal(detail.chapterCount,130);
  assert.equal(detail.playable,false);
});
test('daily release intersection and weekly popularity are distinct; missing ranks never enter ranked shelves',async t => {
  t.mock.timers.enable({apis:['Date'],now:Date.parse('2026-12-31T01:00:00Z')});
  const series = (id,rank) => ({record:{type:'Manga',series_id:id,title:`Book ${id}`,
    url:`https://www.mangaupdates.com/series/${id.toString(36).padStart(7,'0')}/book`,rank:{position:{week:rank}}}});
  const release = (id,date,chapter) => ({record:{chapter,release_date:date},metadata:{series:{series_id:id}}});
  const ctx = {kind:'manga',query:'',page:1,filters:{},json:async (url,options)=>{
    if (url.includes('/releases/days')) return {results:[release(10,'2026-12-30','2'),release(10,'2026-12-30','3.5'),
      release(11,'2026-12-29','2'),release(12,'2026-12-30','52a'),release(13,'2026-12-30','7')]};
    const body = JSON.parse(options.body);
    assert.equal(body.orderby,'week_pos');
    assert.equal(body.include_rank_metadata,true);
    return {total_hits:4,page:1,per_page:25,results:[series(10,8),series(11,1),series(12,3),series(13,null)]};
  }};
  const daily = await manga.search({...ctx,sort:'trending'});
  assert.deepEqual(daily.items.map(x=>[x.weeklyRank,x.latestChapter]),[[3,'52a'],[8,3.5]]);
  const weekly = await manga.search({...ctx,sort:'weekly'});
  assert.deepEqual(weekly.items.map(x=>x.weeklyRank),[1,3,8]);
  for (const provider of [commons,pepper,wiki,letsread]) {
    assert.deepEqual(await provider.search({...ctx,kind:'comic',sort:'weekly'}),{items:[],more:false});
  }
});
