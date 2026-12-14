import {areaList} from '@vant/area-data';

const entries = list => Object.entries(list).map(([code, name]) => ({code, name}));
const provinces = entries(areaList.province_list);
const cities = province => entries(areaList.city_list).filter(row => row.code.slice(0, 2) === province.slice(0, 2));
const districts = city => entries(areaList.county_list).filter(row => row.code.slice(0, 4) === city.slice(0, 4));
const trim = value => String(value ?? '').trim();

export function formatShippingAddress(province, city, district, detail) {
  const parts = [province, city === province ? '' : city, district].filter(Boolean);
  return [...parts, trim(detail)].filter(Boolean).join(' ');
}

// Only consume recognised prefixes. Unrecognised legacy addresses remain available for correction.
export function splitShippingAddress(address) {
  let remaining = trim(address);
  const take = rows => {
    const row = [...rows].sort((a, b) => b.name.length - a.name.length).find(item => remaining.startsWith(item.name));
    if (row) remaining = remaining.slice(row.name.length).trimStart();
    return row;
  };
  const province = take(provinces);
  if (!province) return {province: '', city: '', district: '', detail: remaining};
  const cityRows = cities(province.code);
  const city = take(cityRows) || cityRows.find(row => row.name === province.name);
  const district = city ? take(districts(city.code)) : null;
  return {province: province.code, city: city?.code || '', district: district?.code || '', detail: remaining};
}

export function createShippingAddress(doc) {
  const province = doc.getElementById('order-province');
  const city = doc.getElementById('order-city');
  const district = doc.getElementById('order-district');
  const detail = doc.getElementById('order-address');
  function options(select, rows, placeholder) {
    select.replaceChildren();
    for (const row of [{code: '', name: placeholder}, ...rows]) {
      const option = doc.createElement('option');
      option.value = row.code;
      option.textContent = row.name;
      select.append(option);
    }
    select.disabled = rows.length === 0;
  }
  function updateDistrict() {
    const rows = city.value ? districts(city.value) : [];
    options(district, rows, !city.value ? '请先选择城市' : rows.length ? '请选择区／县' : '该城市不设区县');
    district.required = rows.length > 0;
  }
  function updateCity() {
    const rows = province.value ? cities(province.value) : [];
    options(city, rows, province.value ? '请选择城市' : '请先选择省份');
    if (rows.length === 1) city.value = rows[0].code;
    updateDistrict();
  }
  const label = select => select.value ? select.selectedOptions[0].textContent : '';
  function combined() {
    return formatShippingAddress(label(province), label(city), label(district), detail.value);
  }
  function validate() {
    detail.setCustomValidity(!trim(detail.value) ? '请填写详细地址。' : combined().length > 512 ? '完整收货地址不能超过512个字符，请缩短详细地址。' : '');
  }
  province.addEventListener('change', () => { updateCity(); validate(); });
  city.addEventListener('change', () => { updateDistrict(); validate(); });
  district.addEventListener('change', validate);
  detail.addEventListener('input', validate);
  options(province, provinces, '请选择省份');
  updateCity();
  return {
    reset() { province.value = ''; updateCity(); detail.value = ''; detail.setCustomValidity(''); },
    prefill(address) {
      if (province.value || city.value || district.value || detail.value) return;
      const parsed = splitShippingAddress(address);
      province.value = parsed.province;
      updateCity();
      if (parsed.city) city.value = parsed.city;
      updateDistrict();
      district.value = parsed.district;
      detail.value = parsed.detail;
      validate();
    },
    value() {
      validate();
      if (!province.value || !city.value || (district.required && !district.value)) throw new Error('请选择完整的省、市、区县。');
      if (!detail.checkValidity()) throw new Error(detail.validationMessage);
      return combined();
    }
  };
}
