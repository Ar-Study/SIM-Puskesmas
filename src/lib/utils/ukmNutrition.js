/**
 * Calculate BMI and nutritional status safely from anthropometric measurements.
 *
 * @param {number|string|null|undefined} weightKg - Weight in kilograms (> 0)
 * @param {number|string|null|undefined} heightCm - Height/length in centimeters (> 0)
 * @param {number|string|null|undefined} [ageMonths] - Optional age in months (>= 0)
 * @returns {{ valid: boolean, bmi: number | null, status: string }}
 */
export function calculateBmiAndNutritionStatus(weightKg, heightCm, ageMonths = null) {
  const invalidResult = {
    valid: false,
    bmi: null,
    status: 'Data tidak valid'
  };

  if (weightKg === null || weightKg === undefined || weightKg === '' ||
      heightCm === null || heightCm === undefined || heightCm === '') {
    return invalidResult;
  }

  const weight = Number(weightKg);
  const height = Number(heightCm);

  if (!Number.isFinite(weight) || !Number.isFinite(height) || weight <= 0 || height <= 0) {
    return invalidResult;
  }

  if (ageMonths !== null && ageMonths !== undefined && ageMonths !== '') {
    const age = Number(ageMonths);
    if (!Number.isFinite(age) || age < 0) {
      return invalidResult;
    }
  }

  const heightMeters = height / 100;
  const rawBmi = weight / (heightMeters * heightMeters);

  if (!Number.isFinite(rawBmi) || rawBmi <= 0) {
    return invalidResult;
  }

  const bmi = Math.round(rawBmi * 100) / 100;

  let status = 'Gizi Baik';
  if (bmi < 18.5) {
    status = 'Gizi Kurang';
  } else if (bmi < 25) {
    status = 'Gizi Baik';
  } else if (bmi < 30) {
    status = 'Gizi Lebih';
  } else {
    status = 'Obesitas';
  }

  return {
    valid: true,
    bmi,
    status
  };
}
