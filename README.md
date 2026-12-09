# Slidive — прототип

Terraform-провайдер `slidive/slidive` (`terraform-provider-slidive`).

Багаторівневі «зумні» схеми інфраструктури з Terraform-коду. Кожен блок на схемі
клікабельний: камера влітає в нього і показує наступний рівень деталізації.

```
example/main.tf ──terraform──▶ provider (data sources) ──▶ files map ──local_file──▶ example/site/
                                                                     (або aws_s3_object)
```

## Швидкий старт

Потрібні Go ≥ 1.22, Terraform ≥ 1.5 і make.

```bash
make demo      # build → встановлення в локальне дзеркало → terraform init → apply
open example/site/index.html          # macOS; Linux: xdg-open
```

Без Go і Terraform: готовий результат лежить у `prebuilt-site/`. Відкрийте
`prebuilt-site/index.html` у браузері.

Інші цілі: `make plan`, `make test`, `make clean`.

Провайдер не опубліковано в реєстрі, тому `make` кладе бінарник у `.mirror/` і
генерує `dev.tfrc` з `filesystem_mirror` (Terraform бере його через
`TF_CLI_CONFIG_FILE`). Ваш `~/.terraformrc` не змінюється.

## Data sources

| Data source | Призначення | Ключові атрибути |
|---|---|---|
| `slidive_component` | блок на схемі | `id`, `ref`/`type` (автовизначення), `title`, `kind`, `cloud`, `service`, `description` (mini-markdown), `meta`, `x`/`y` (цілі, сітка), `detail` = layout наступного рівня, `style` |
| `slidive_group` | контейнер-власник блоків, може бути вкладеним | `id`, `ref`/`type`, `title`, `kind`, `cloud`, `service`, `exposure`, `components`, `groups` (вкладені), `boundary` (блоки на межі), `meta`, `style` |
| `slidive_relation` | стрілка між блоками **або групами** одного layout | `from`, `to`, `label`, `kind`, `bidirectional`, `style` |
| `slidive_layout` | один рівень / «слайд» | `id`, `title`, `description`, `components` (поза групами), `groups` (верхній рівень), `relations`, `style`, `tilt` |
| `slidive_style` | CSS-декларації для картки, рамки групи, layout або лінії | `name`, `css` (inline або `file("x.css")`) |
| `slidive_bundle` | збирає сайт | `root`, `title`, `tilt` → `files` (map шлях ⇒ вміст) |

Кожен data source повертає `spec`, тобто JSON у типізованому конверті, який
передається далі: `components = [data.slidive_component.api.spec]`. Якщо передати
spec не того типу, буде зрозуміла помилка.

### Нахил полотна (`tilt`)

Кут нахилу задається в градусах: від `0` (погляд згори під прямим кутом) до `75`.

За замовчуванням `tilt = 0`, тобто всі рівні пласкі.

```hcl
data "slidive_layout" "platform" {
  ...
  tilt = 32           # 3D-нахил лише для цього рівня
}

data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
  tilt = 32           # нахил для всіх рівнів без власного tilt
}
```

Пріоритет: `tilt` рівня, далі `tilt` у bundle, далі `0`. У пласкому вигляді вимкнено
паралакс і перспективу, тож картки стоять точно у своїх клітинках. Під час показу
клавіша `T` перемикає всі рівні між пласким виглядом і 3D: пласкі рівні отримують
нахил 32°, а нахилені стають пласкими.

### Типи, незалежні від хмари, і каталог

Кожен елемент описують три незалежні поля:

| Поле | Що означає | Від чого залежить |
|---|---|---|
| `kind` | нейтральна роль | форма, колір, легенда |
| `service` | конкретний сервіс («RDS», «VNet», «Worker») | підпис на картці |
| `cloud` | `aws`, `azure`, `gcp`, `cloudflare`, `k8s` або своє значення | значок хмари |

- Ролі блоків: `service`, `function`, `database`, `cache`, `queue`, `storage`, `gateway`,
  `loadbalancer`, `cdn`, `dns`, `security`, `user`, `external`, `generic`.
- Ролі груп: `account`, `region`, `zone`, `network`, `subnet`, `resource_group`,
  `cluster`, `boundary`, `external`, `generic`, плюс `exposure = public | private`.

Явно задавати ці поля не обов'язково. Їх можна вивести автоматично:

```hcl
data "slidive_component" "db" {
  id  = "orders-db"
  ref = aws_db_instance.orders.arn     # → kind=database, cloud=aws, service=RDS,
}                                      #   title=orders, meta: region, account, arn

data "slidive_group" "app" {
  id       = "app"
  ref      = azurerm_subnet.app.id     # → kind=subnet, cloud=azure, service=Subnet
  exposure = "private"
  ...
}

data "slidive_component" "zone" {
  id   = "zone"
  type = "cloudflare_zone"             # id Cloudflare/K8s непрозорі → вказуємо тип ресурсу
}
```

- **`ref`** розуміє:
  - AWS ARN і короткі EC2 id: `vpc-`, `subnet-`, `igw-`, `nat-`, `i-`, `sg-` тощо;
  - Azure resource ID;
  - GCP `projects/...` і self_link.

  З `ref` також беруться регіон, акаунт, підписка чи проєкт і ім'я. Вони потрапляють
  у `meta`, а ім'я використовується як `title` за замовчуванням.
- **`type`** — тип Terraform-ресурсу або будь-який ваш власний тип. Якщо задано і
  `ref`, і `type`, перевага в `type`.
- **Пріоритет** такий: явне значення, далі каталог, далі `generic` + попередження на
  `plan` з переліком ключів, які варто додати в каталог.
- **Вбудований каталог** (`internal/provider/catalog.json`, близько 100 записів)
  покриває AWS, Azure, GCP, Cloudflare і Kubernetes (разом із `helm_release`).

**Власний каталог** — це JSON-масив записів у блоці провайдера:

```hcl
provider "slidive" {
  catalog = file("${path.module}/catalog.json")   # або jsonencode([...])
}
```

```json
[
  {"match": ["type:acme_go_package"],  "service": "Go package",  "kind": "service"},
  {"match": ["type:acme_grpc_client"], "service": "gRPC client", "kind": "external"},
  {"match": ["aws:kafka:cluster", "type:aws_msk_cluster"], "service": "Kafka (MSK)"}
]
```

- **Ключі `match`:**
  - `type:<тип>`;
  - `aws:<service>[:<resource type>]`;
  - `azure:<namespace>/<type>[/<child>]`;
  - `gcp:[<api>:]<collection>`.

  `*` у кінці ключа робить його запасним шаблоном: наприклад, `type:datadog_*` задає
  лише хмару.
- **Пріоритет над вбудованим каталогом.** Власні записи перевіряються першими.
- **Поля збираються по одному.** Можна перевизначити лише `service`, а `kind` і
  `cloud` візьмуться з вбудованого запису (так у прикладі зроблено «Kafka (MSK)»).
- **Помилки в каталозі видно на `plan`**, разом із номером запису.

### Типи зв'язків (`slidive_relation.kind`)

| kind | вигляд | для чого |
|---|---|---|
| `sync` *(default)* | суцільна сіра | запит / відповідь (HTTP, gRPC) |
| `async` | жовтий пунктир, «тече» | подія / повідомлення (queue, pub/sub) |
| `data` | товста зелена | читання / запис даних (SQL, S3) |
| `stream` | блакитні точки, «течуть» | реплікація, стрімінг, CDC |
| `network` | фіолетовий довгий пунктир | мережевий шлях (IGW, NAT, VPN, peering) |
| `dependency` | тонкий сірий пунктир | «використовує / залежить від» |
| `control` | рожевий штрих-пунктир | деплой, керування, конфігурація |

`bidirectional = true` малює стрілки з обох кінців. `style` дозволяє перевизначити
лінію власним CSS (`stroke`, `stroke-dasharray`…). Легенда в правому верхньому
куті показує лише ті типи, що є на поточному рівні.

### Групи (`slidive_group`)

Група **володіє** своїми блоками, тож кожен блок належить максимум одній групі.
Групи вкладаються одна в одну: `account > network > subnet`.

```hcl
data "slidive_group" "vpc" {
  id       = "vpc"
  title    = "10.20.0.0/16"
  ref      = aws_vpc.main.arn                    # → kind=network, service=VPC
  groups   = [data.slidive_group.public.spec, data.slidive_group.app.spec]
  boundary = [data.slidive_component.igw.spec]   # IGW малюється НА рамці VPC
}
```

- **`kind`** задає вигляд рамки: `account`, `region`, `zone`, `network`, `subnet`,
  `resource_group`, `cluster`, `boundary` (межа довіри), `external` (поза нашим
  периметром), `generic`. `exposure = public | private` фарбує рамку в зелений або синій.
- **Рамка рахується автоматично** з клітинок учасників. Зазори між колонками й
  рядками розширюються під кількість вкладених рамок, тож вони не налазять одна на одну.
- **`boundary`** — елементи «на межі» (IGW, NAT, LB, VPN). Поставте такий блок у
  клітинку поруч із групою, і рамка пройде через його центр.
- **Стрілка може вести до групи цілком**, наприклад `CI/CD → prod-account`.
- Клік по мітці групи відкриває панель з `description`, `meta` і списком учасників.

Що перевіряється на `plan`:
- коли в layout є групи, всі блоки мають `x`/`y`;
- два блоки не можуть стояти в одній клітинці;
- `id` унікальні серед блоків і груп;
- в області групи немає «чужих» блоків;
- групи-сусіди не перетинаються;
- `boundary`-блок стоїть поза внутрішньою областю групи.

Приклад помилки:

```
component "assets" (x=4, y=2) is inside the area of group "vpc" (x 3..5, y 0..2)
but is not its member; move it or add it to the group
```

## Чому так

- **Data sources, а не resources.** Схема нічого не створює у світі, тому вона є
  чистою функцією. Diff документації видно в plan через зміну вмісту `local_file` / `aws_s3_object`.
- **Viewer вбудовано в бінарник (`go:embed`).** Версія провайдера дорівнює версії
  viewer'а, і результат відтворюваний.
- **Провайдер нічого не пише сам.** Він повертає `files`, а куди їх покласти, вирішує
  користувач. Для S3 потрібна та сама `for_each` з `aws_s3_object` (+ `content_type`
  за розширенням).
- **`meta` приймає будь-які атрибути реальних ресурсів**
  (`aws_db_instance.x.engine_version`…), тож схема не застаріває. Не кладіть туди
  секрети і не публікуйте сайт відкрито.

## Viewer

Без залежностей, класичні `<script>`, тому працює з `file://`. Що вміє:
- CSS 3D: за замовчуванням вигляд згори, за `tilt > 0` нахилена площина з паралаксом від миші;
- клік на блок із `detail` запускає політ камери в блок і показ наступного рівня;
  `Esc` або breadcrumbs повертають назад;
- клік на блок без `detail` або кнопка `i` відкриває панель з описом і `meta`;
- deep links: `index.html#/orders-api` (кнопка «назад» у браузері теж працює);
- легенда показує лише типи з поточного рівня; `L` ховає або показує її;
- `T` перемикає всі рівні між пласким виглядом і 3D;
- позначка хмари з'являється лише там, де хмара змінюється відносно батьківської групи.

## Обмеження прототипу

- Розкладка лише по сітці `x`/`y` (авто-сітка тільки для рівнів без груп), стрілки прямі.
- Позиція є атрибутом блоку, тож блок, перевикористаний на кількох рівнях, стоїть
  у тій самій клітинці всюди (в прикладі так зроблено з Orders DB та Event bus).
- Наконечники стрілок беруть колір лінії через SVG `context-stroke`
  (Chrome 124+, Firefox, Safari 17.2+).
- Немає посилань між різними state/проєктами (кореневий «зміст» організації).
- Під мобільні екрани не оптимізовано (орієнтовано на презентації).
