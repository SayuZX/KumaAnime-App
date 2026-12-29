'use strict';

const {FieldValue, allow, valid, exact, integer, segment, text, map, list, uidKey} = require('./nova-access-common.cjs');
const flags = new Set(["swipeReply", "doubleTap", "typing", "autoDraft", "showUnread", "keepArchived", "linkPreview", "autoGif", "notifications", "directNotifications", "groupNotifications", "communityNotifications", "clanNotifications", "callNotifications", "voiceCallNotifications", "videoCallNotifications", "requestNotifications", "friendNotifications", "notifyMentions", "notifyReplies", "notifyReactions", "vibration", "sound", "chatPreview", "badge", "inAppSounds", "autoWifi", "sendOnEnter", "autoVoice", "quietHours", "mentionsOnly", "hidePreview", "doNotDisturb", "autoMobile", "autoRoaming"]);
const roomKeys = new Set(["nickname", "appearance", "wallpaper", "quickReaction", "density", "incomingColor", "outgoingColor", "fontSize", "bubbleRadius", "swipeReply", "doubleTap", "typing", "autoDraft", "linkPreview", "autoGif", "autoVoice", "sendOnEnter", "muteUntil", "notifications", "sound", "vibration", "chatPreview", "hidePreview", "notifyMentions", "notifyReplies", "notifyReactions", "callNotifications", "voiceCallNotifications", "videoCallNotifications", "mentionsOnly", "quietHours", "quietStart", "quietEnd", "timezoneOffset", "notificationTone", "vibrationPattern", "autoWifi", "autoMobile", "autoRoaming", "retentionDays"]);
const privacy = new Set(["avatarPrivacy", "bannerPrivacy", "bioPrivacy", "lastSeenPrivacy", "onlinePrivacy", "activityPrivacy", "watchingPrivacy", "listeningPrivacy", "worldPrivacy", "friendsPrivacy", "boardPrivacy", "wishlistPrivacy", "achievementPrivacy", "connectionsPrivacy", "messagePrivacy", "callPrivacy", "videoCallPrivacy", "friendPrivacy", "invitePrivacy", "communityInvitePrivacy", "clanInvitePrivacy", "mentionPrivacy", "forwardPrivacy"]);
const scopes = new Set(['everyone','friends','selected','mutual','nobody']);
const accountProfile = ['presence','showLastSeen','showOnline','sendReadReceipts','messagePreview'];
for(const field of accountProfile.slice(1))flags.add(field);
roomKeys.add('archivedAt');
flags.add('contentReleaseNotifications');
const personal = new Set(['alwaysAllow','neverAllow','selected']);
const swipe = new Set(['read','pin','archive','mute']);
const choices = {
  presence:new Set(['online','away','busy','offline']),
  wallpaper: new Set(['none','dots','waves','sakura','grid','glow','solid','gradient','abstract','anime','nature','minimal','dynamic','seasonal','gallery']),
  swipeRight:swipe,swipeRightFull:swipe,swipeLeft:swipe,swipeLeftFull:swipe,
  notificationTone:new Set(['default','ringtone','alarm']),vibrationPattern:new Set(['default','short','double']),
};
const unique = (values,n,fn=segment) => list(values,n) && new Set(values).size===values.length && values.every(fn);
const keys = new Set(['pinned','favorites','archived','unreadMarks','hiddenCategories','folderTypes','acceptedRequests']);
function check(key,value) {
  if (flags.has(key)) return typeof value==='boolean';
  if (privacy.has(key)) return scopes.has(value);
  if (Object.hasOwn(choices,key)) return choices[key].has(value);
  if (keys.has(key)) return unique(value,5000);
  if (personal.has(key)) return unique(value,500,uidKey);
  switch(key){
    case 'appearance': case 'appearanceLibrary': {
      if (value==='')return true;
      if (typeof value!=='string' || Buffer.byteLength(value)>(key==='appearance'?4096:32768))return false;
      try{const parsed=JSON.parse(value);return map(parsed)||Array.isArray(parsed);}catch{return false;}
    }
    case 'savedMessages': return unique(value,5000, id=>typeof id==='string' && id.split('/').length===2 && id.split('/').every(segment));
    case 'folders':return list(value,128) && value.every(f=>exact(f,['id','name','color','emoji','conversationIds','excludedConversationIds']) &&
      segment(f.id) && text(f.name,128) && text(f.color,64) && text(f.emoji,64) && unique(f.conversationIds,5000) && unique(f.excludedConversationIds,5000)) &&
      new Set(value.map(f=>f.id)).size===value.length;
    case 'muteUntil':return integer(value,-1,8640000000000000);
    case 'archivedAt':case 'callHistoryReadThrough':return integer(value,0,8640000000000000);
    case 'readMissedCalls':return unique(value,100);
    case 'nickname':return text(value,80);
    case 'quickReaction':return text(value,32)&&value.trim().length>0;
    case 'density':return integer(value,-1,1);
    case 'fontSize':return value===0||integer(value,12,24);
    case 'bubbleRadius':return integer(value,0,32);
    case 'incomingColor':case 'outgoingColor':return integer(value,0,0xffffffff);
    case 'quietStart':case 'quietEnd':return integer(value,0,1439);
    case 'timezoneOffset':return integer(value,-840,840);
    case 'retentionDays':return integer(value,0,365);
    default:return false;
  }
}
function known(key) {
  return key==='archivedAt'||flags.has(key)||privacy.has(key)||Object.hasOwn(choices,key)||keys.has(key)||personal.has(key)||
    ['appearance','appearanceLibrary','savedMessages','folders','muteUntil','callHistoryReadThrough','readMissedCalls','nickname','quickReaction','density','fontSize','bubbleRadius','incomingColor','outgoingColor','quietStart','quietEnd','timezoneOffset','retentionDays'].includes(key);
}
async function settingsWrite(ctx,write){
  const {uid}=ctx;
  const {keys:[,owner,,scope],data,before,op,merge}=write;
  allow(owner===uid && await ctx.chat() && op==='set' && !merge && exact(data,['version','revision','values']));
  const account=scope==='account';
  const roomId=scope.slice(5);
  valid(account || (scope.startsWith('room_') && segment(roomId)));
  valid(data.version===1 && data.revision===(before?.revision??0)+1 && map(data.values));
  const next={...before?.values};
  const touched=Object.keys(data.values);
  valid(touched.length);
  for(const key of touched){
    const value=data.values[key];
    valid(known(key) && (account? !['nickname','muteUntil','archivedAt'].includes(key):roomKeys.has(key)));
    if(value===null)delete next[key];else{valid(check(key,value));next[key]=value;}
  }
  valid(Buffer.byteLength(JSON.stringify(next))<=512*1024);
  if(account){
    const conflicts=new Set(next.neverAllow);
    valid(!next.alwaysAllow?.some(id=>conflicts.has(id)));
    if(touched.some(key=>privacy.has(key)||personal.has(key)))ctx.socialChanged=true;
    if(touched.some(key=>accountProfile.includes(key))){
      const profile = await ctx.profile();
      ctx.chatPrefs = {...profile.nchatPrefs};
      for (const key of accountProfile) {
        if (touched.includes(key))ctx.chatPrefs[key]=next[key]??(key==='presence'?'online':true);
      }
    }
  }else if(touched.includes('muteUntil')){
    const path=`users/${uid}/mutedChats/${roomId}`;
    allow(!ctx.writes.has(path));
    (ctx.mutes??=[]).push({path,until:next.muteUntil??0});
  }
  data.values=next;
  ctx.charge('chatSettings',180);
}
function projectSettings(ctx){
  if(ctx.socialChanged || ctx.chatPrefs)ctx.tx.update(ctx.db.doc(`users/${ctx.uid}`),{
    ...(ctx.socialChanged && {socialRevision:FieldValue.serverTimestamp()}),
    ...(ctx.chatPrefs && {nchatPrefs:ctx.chatPrefs}),
  });
  for(const {path,until} of ctx.mutes??[]){
    if(until===-1||until>Date.now())ctx.tx.set(ctx.db.doc(path),{muted:true,until});
    else ctx.tx.delete(ctx.db.doc(path));
  }
}
module.exports={settingsWrite,projectSettings};
