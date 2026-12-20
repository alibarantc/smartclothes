const test = require('node:test');
const assert = require('node:assert/strict');
const {requestFor,normalize} = require('./provider');
test('invalid input',()=>{
  for (const value of [null,{}, {name:' '},{latitude:91,longitude:0}])
    assert.equal(requestFor(value),null);
});
test('coordinates',()=>assert.deepEqual(requestFor({latitude:39.952,longitude:32}),
  ['forecast',{q:'39.95,32.00',days:'1'}]));
test('city search',()=>{
  assert.deepEqual(requestFor({name:' İzmir '}),['search',{q:'İzmir'}]);
  assert.equal(normalize('search',[{lat:38,lon:27}]).results[0].longitude,27);
});
test('rain and temperature',()=>{
  const result=normalize('forecast',{current:{temp_c:0,condition:{code:1183}}});
  assert.equal(result.current.weather_code,61);
  assert.equal(result.current.temperature_2m,0);
  assert.throws(()=>normalize('forecast',{}));
});
