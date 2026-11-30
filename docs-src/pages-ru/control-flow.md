---
title: Управление потоком
order: 14
section: Язык
description: if, while, for, break, continue, match и defer в Zark: все формы с примерами и граничными случаями
---

Управляющих конструкций немного, и у каждой одна форма записи. Условие пишется в круглых скобках, а фигурные скобки блока обязательны всегда, даже для одного оператора.

## `if` / `else`

```zark run
void main() {
    const auto n = 7;
    if (n > 10) {
        println("больше десяти");
    } else if (n > 5) {
        println("между пятью и десятью");
    } else {
        println("пять или меньше");
    }
}
```

Условие обязано быть `bool`. Число или указатель в роли условия не принимаются, нужно явное сравнение:

```zark error fragment
const auto n = 5;
if (n) { println("да"); }
```

Фигурные скобки обязательны:

```zark error fragment
const auto n = 5;
if (n > 3) println("да");
```

`if` — это оператор, а не выражение: `auto x = if ...;` не пишется. Когда нужно выбрать значение по условию, используйте [`match`](#match-как-выражение) или заранее заведённую переменную:

```zark run
void main() {
    const auto n = 7;
    auto kind = "мало";
    if (n > 5) { kind = "много"; }
    println("{kind}");

    const auto size = match (n > 5) {
        true => "большой",
        false => "маленький",
    };
    println("{size}");
}
```

## `while`

```zark run
void main() {
    auto i = 0;
    while (i < 3) {
        println("i = {i}");
        i += 1;
    }

    auto n = 100;
    while (n > 1) {
        n /= 3;
    }
    println("{n}");
}
```

Бесконечный цикл пишется как `while (true) { ... }` и покидается через `break` или `return`.

## `for` по диапазону

`for (auto i : a..b)` перебирает целые от `a` включительно до `b` **не включая**. Если `a >= b`, цикл не выполнится ни разу. Конец диапазона вычисляется один раз до начала цикла.

```zark run
void main() {
    for (auto i : 0..4) {
        println("{i}");
    }
    for (auto i : 5..5) { println("не печатается"); }
    for (auto i : 3..0) { println("тоже не печатается"); }
    const auto n = 3;
    auto sum = 0;
    for (auto i : 1..n + 1) { sum += i; }
    println("{sum}");
}
```

Включающей формы `0..=3` нет: пишите `0..4`. Обратного хода тоже нет. Для обратного прохода используйте `while`:

```zark run
void main() {
    auto i = 3;
    while (i > 0) {
        i -= 1;
        println("{i}");
    }
}
```

Диапазон существует только внутри `for`: сохранить `0..3` в переменную нельзя.

Переменная цикла неизменяема внутри тела:

```zark error fragment
for (auto i : 0..3) {
    i += 1;
}
```

## `for` по коллекции

`for (auto x : seq)` перебирает элементы массива, среза или любого значения с методом `slice()` (например, `List`). `for (auto [i, x] : seq)` добавляет индекс.

```zark run
void main() {
    const auto arr = [10, 20, 30];
    for (auto x : arr) { println("{x}"); }
    for (auto [i, x] : arr) { println("{i}: {x}"); }
    for (auto c : "abc") { println("{c}"); }

    auto list = List<i64>::init(c_allocator());
    defer list.deinit();
    list.push(7) catch return;
    list.push(8) catch return;
    for (auto [i, v] : list) { println("{i} {v}"); }
}
```

Строка перебирается побайтово: `c` здесь число типа `u8` (97, 98, 99). Элемент — это **копия**. Чтобы изменить элементы на месте, идите по индексу:

```zark run
void main() {
    auto xs = [1, 2, 3];
    for (auto i : 0..xs.len) {
        xs[i] *= 10;
    }
    println("{xs}");
}
```

Перебирать число нельзя:

```zark error fragment
for (auto x : 5) { println("{x}"); }
```

## `break` и `continue`

`break` выходит из ближайшего цикла, `continue` переходит к следующей итерации. Чтобы выйти из внешнего цикла, поставьте перед ним метку и назовите её в `break` или `continue`.

```zark run
void main() {
    auto i = 0;
    while (true) {
        i += 1;
        if (i == 2) { continue; }
        if (i > 4) { break; }
        println("i = {i}");
    }

    for (auto a : 0..3) {
        for (auto b : 0..3) {
            if (b == 1) { break; }
            println("a={a} b={b}");
        }
    }
}
```

Метка пишется перед `for` или `while`:

```zark run
void main() {
    auto found = 0;
    rows: for (auto i : 0..5) {
        for (auto j : 0..5) {
            if (j == 3) { continue rows; }
            if (i == 2) { break rows; }
            found += 1;
        }
    }
    println("{found}");
}
```

`break` и `continue` работают и внутри `match`, влияя на объемлющий цикл:

```zark run
void main() {
    for (auto x : [1, 2, 3, 4, 5]) {
        match (x) {
            2 => continue;
            4 => break;
            _ => {}
        }
        println("{x}");
    }
}
```

## `match`

`match` сравнивает значение с образцами сверху вниз и выполняет первую подходящую ветку. «Проваливания» между ветками нет.

```zark run
enum Dir { North, East, South, West }

void main() {
    const Dir d = Dir::East;
    match (d) {
        Dir::North => println("вверх");
        Dir::East, Dir::West => println("вбок");
        _ => println("вниз");
    }

    const auto n = 3;
    match (n) {
        1, 2 => println("мало");
        3 => {
            println("три");
        }
        _ => {}
    }

    const auto cmd = "stop";
    match (cmd) {
        "go" => println("едем");
        "stop" => println("стоим");
        _ => println("непонятно");
    }
}
```

Что можно разбирать: целые числа, символы (`'a'`), enum, строки (через `==`), указатели и union. Образец может быть литералом или константой, несколько образцов в одной ветке разделяются запятой. Диапазонов (`1..5`) в образцах нет.

Ветка `match`-инструкции — это инструкция: она заканчивается `;`, а после блока ничего не пишется. Ветки `match`-выражения разделяются запятой (перед закрывающей `}` её можно не ставить).

Ветка `_` — «всё остальное». В **операторе** `match` она необязательна для целых чисел, строк и указателей: если ничего не подошло, ничего не произойдёт. Для enum, union и `bool` `match` исчерпываем и в операторе (для `bool` нужны оба значения), а выражению `match` для остальных типов нужна ветка `_`.

```zark run
void main() {
    const auto n = 5;
    match (n) {
        1 => println("a");
    }
    println("после match");
}
```

### Union и привязка payload

Для union образец `Тип::Вариант(имя)` привязывает содержимое варианта к имени. Привязанное значение только для чтения, оно живёт внутри ветки.

```zark run
union Shape {
    f64 Circle;
    i64 Rect;
    Empty;
}

void describe(Shape s) {
    match (s) {
        Shape::Circle(r) => println("круг r = {r}");
        Shape::Rect(w) => println("квадрат {w}x{w}");
        Shape::Empty => println("пусто");
    }
}

void main() {
    describe(Shape::Circle(1.5));
    describe(Shape::Rect(4));
    describe(Shape::Empty);
}
```

Если payload не нужен, пишите вариант без скобок: `Shape::Empty` (у варианта без payload) или `Shape::Circle(_)`.

### `match` как выражение

`match` может стоять справа от `=`, в `return`, в аргументе. Ветки тогда — выражения (или блоки, значением которых служит последнее выражение), все приводятся к одному типу.

```zark run
enum Level { Low, Mid, High }

i64 score(Level l) {
    return match (l) {
        Level::Low => 1,
        Level::Mid => 5,
        Level::High => 10,
    }
}

void main() {
    const auto x = 4;
    const auto word = match (x) {
        1 => "один",
        2 => "два",
        _ => "много",
    };
    println("{word} {score(Level::High)}");

    const auto doubled = match (x) {
        4 => {
            const auto t = x * 2;
            t + 1;
        },
        _ => 0,
    };
    println("{doubled}");
}
```

У `match`-выражения есть жёсткое требование: он должен быть **исчерпывающим**. Покройте все варианты или добавьте `_`:

```zark error
enum D { N, E }

void main() {
    const D d = D::E;
    const auto v = match (d) {
        D::N => 1,
    };
    println("{v}");
}
```

Ветка может не давать значение вовсе, а выходить из функции или цикла через `return`, `break`, `continue`:

```zark run
i64 first_positive(i64[] xs) {
    for (auto x : xs) {
        const auto ok = match (x > 0) {
            true => x,
            false => continue,
        };
        return ok;
    }
    return -1;
}

void main() {
    println("{first_positive([-3, 0, 4, 9])}");
    println("{first_positive([-1, -2])}");
}
```

## `defer` и `errdefer`

`defer оператор` откладывает оператор до выхода из текущего блока: через конец блока, `return`, `break` или `continue`. Несколько `defer` выполняются в обратном порядке, последний объявленный — первым.

```zark run
void main() {
    defer println("объявлен первым, выполнится последним");
    defer println("объявлен вторым, выполнится первым");
    println("тело");
}
```

`defer` привязан к **блоку**, а не к функции. В цикле он срабатывает на каждой итерации:

```zark run
void main() {
    for (auto i : 0..3) {
        defer println("конец итерации {i}");
        if (i == 1) { continue; }
        println("тело {i}");
    }
}
```

Откладывать можно и блок:

```zark run
i64 work() {
    auto x = 1;
    defer {
        println("очистка, x = {x}");
        x = 100;
    }
    return x;
}

void main() {
    println("{work()}");
}
```

Значение `return` вычисляется **до** `defer`, поэтому `work()` вернул `1`, хотя `defer` потом записал в `x` число 100.

Типичное применение — освободить ресурс сразу после получения:

```zark run
!void main() {
    auto list = List<i64>::init(c_allocator());
    defer list.deinit();
    list.push(1)?;
    list.push(2)?;
    println("{list.slice()}");
}
```

### `errdefer`

`errdefer` — то же самое, но только на путях, где функция вернула **ошибку** (`return error.X`, `?` на ошибке и т. п.). На успешном выходе он не выполняется. Идеален для отката частично созданного:

```zark run
!i64 make(i64 n) {
    errdefer println("откат: make({n}) провалился");
    defer println("в любом случае: завершили make({n})");
    if (n < 0) { return error.Negative; }
    return n * 2;
}

void main() {
    println("{make(5) catch 0}");
    println("{make(-1) catch 0}");
}
```

Подробнее про ошибки: [ошибки и опциональные значения](errors-and-optionals.md).

## Чего нет

- Тернарного оператора `a ? b : c` (используйте `match` или `if`).
- `do { } while`, `loop`, меток `'outer:`.
- `switch` с проваливанием.
- `goto`.
- Диапазонов в `match` и включающих диапазонов `0..=n`.

Всё это сделано сознательно: одна форма на одно действие.

## Что дальше

- Как оформлять код в функции: [функции](functions.md).
- Составные типы и их разбор: [структуры, union и enum](structs-unions-enums.md).
