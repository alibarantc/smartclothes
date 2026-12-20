const codes = new Map();
for (const [wmo, group] of [
  [0,[1000]], [2,[1003]], [3,[1006,1009]], [45,[1030,1135]], [48,[1147]],
  [51,[1150,1153]], [56,[1072,1168,1171]], [61,[1063,1180,1183]],
  [63,[1186,1189]], [65,[1192,1195]], [66,[1198,1201]],
  [71,[1066,1210,1213]], [73,[1216,1219]], [75,[1114,1117,1222,1225]],
  [77,[1069,1204,1207,1237,1249,1252,1261,1264]],
  [80,[1240]], [81,[1243]], [82,[1246]], [85,[1255]], [86,[1258]],
  [95,[1087,1273,1276,1279,1282]]
]) for (const code of group) codes.set(code, wmo);

function requestFor(body) {
  if (typeof body?.name === 'string') {
    const q = body.name.trim();
    if (q.length >= 2 && q.length <= 80) return ['search', {q}];
    return null;
  }
  const lat = body?.latitude, lon = body?.longitude;
  if (!Number.isFinite(lat) || !Number.isFinite(lon) ||
      Math.abs(lat)>90 || Math.abs(lon)>180) return null;
  return ['forecast', {q:lat.toFixed(2)+','+lon.toFixed(2), days:'1'}];
}

function normalize(mode, data) {
  if (mode === 'search') return {results:data.slice(0,10).map(city => ({
    name:city.name, admin1:city.region, country:city.country,
    latitude:city.lat, longitude:city.lon
  }))};
  const c = data.current, day = data.forecast?.forecastday?.[0]?.day;
  if (!Number.isFinite(c?.temp_c)) throw Error('Invalid temperature');
  return {current:{
    temperature_2m:c.temp_c, apparent_temperature:c.feelslike_c,
    wind_speed_10m:c.wind_kph, precipitation:c.precip_mm,
    relative_humidity_2m:c.humidity, weather_code:codes.get(c.condition?.code)
  }, daily:{temperature_2m_min:[day?.mintemp_c], temperature_2m_max:[day?.maxtemp_c]}};
}
module.exports = {requestFor, normalize};
