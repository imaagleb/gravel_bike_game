extends RefCounted

const LABELS := ["Равнина", "Лёгкий подъём", "Средний подъём", "Сложный подъём", "Экстремальный", "Выше лимита"]
const COLORS := ["8ae4bc", "b8df76", "ffd477", "ff995c", "ff655f", "ff64ae"]
const LIMIT := 15.

static func band(grade: float) -> int:
	if grade > LIMIT:
		return 5
	if grade >= 12.:
		return 4
	if grade >= 8.:
		return 3
	if grade >= 5.:
		return 2
	return 1 if grade >= 3. else 0
