const {onRequest} = require('firebase-functions/v2/https');
const {defineSecret} = require('firebase-functions/params');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {requestFor, normalize} = require('./provider');
initializeApp();
const key = defineSecret('WEATHER_API_KEY');

exports.smartWeather = onRequest({
  region:'europe-west1', secrets:[key], maxInstances:3, timeoutSeconds:15
}, async (req,res) => {
  res.set('Cache-Control','no-store');
  if (req.method !== 'POST') return res.sendStatus(405);
  const token = /^Bearer (\S+)$/.exec(req.get('authorization') || '');
  if (!token) return res.sendStatus(401);
  try {
    await getAuth().verifyIdToken(token[1]);
  } catch {
    return res.sendStatus(401);
  }
  const request = requestFor(req.body);
  if (!request) return res.sendStatus(400);
  const [mode,params] = request;
  try {
    const url = new URL('https://api.weatherapi.com/v1/'+mode+'.json');
    url.search = new URLSearchParams({...params,key:key.value()});
    const response = await fetch(url,{signal:AbortSignal.timeout(6000),redirect:'error'});
    const data = await response.json();
    if (!response.ok) return res.sendStatus(data.error?.code===2007 ? 429 : 502);
    return res.json(normalize(mode,data));
  } catch {
    return res.sendStatus(502);
  }
});
