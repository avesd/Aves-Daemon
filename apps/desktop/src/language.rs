#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Language {
    English,
    Chinese,
    Spanish,
    Japanese,
}

impl Language {
    pub fn from_locale(locale: &str) -> Self {
        let tag = locale
            .split(['-', '_', '.', '@'])
            .next()
            .unwrap_or_default();
        match tag.to_ascii_lowercase().as_str() {
            "ja" => Self::Japanese,
            "es" => Self::Spanish,
            "zh" => Self::Chinese,
            _ => Self::English,
        }
    }

    pub fn text(self, message: Message) -> &'static str {
        // Column order follows Language: English, Simplified Chinese, Latin American Spanish, Japanese.
        let translations: [&str; 4] = match message {
            Message::TrackAircraft => {
                ["Track aircraft", "查看航班", "Seguir vuelo", "航空機を追跡"]
            }
            Message::SunPath => [
                "View sun path",
                "查看太阳轨迹",
                "Ver recorrido solar",
                "太陽の軌道を見る",
            ],
            Message::BridgeSchedule => [
                "View lift schedule",
                "查看开桥时间",
                "Ver horarios del puente",
                "開橋時刻を見る",
            ],
            Message::BridgeStatus => [
                "View bridge status",
                "查看桥梁状态",
                "Ver estado del puente",
                "橋の状況を見る",
            ],
            Message::TideChart => [
                "View tide chart",
                "查看潮汐表",
                "Ver tabla de mareas",
                "潮汐表を見る",
            ],
            Message::Weather => [
                "View local weather",
                "查看当地天气",
                "Ver el tiempo local",
                "現地の天気を見る",
            ],
            Message::BridgeMap => [
                "View bridge",
                "在地图上查看桥梁",
                "Ver puente",
                "地図で橋を見る",
            ],
            Message::StationMap => [
                "View station",
                "在地图上查看车站",
                "Ver estación",
                "地図で駅を見る",
            ],
            Message::StationSearch => ["Find station", "查找车站", "Buscar estación", "駅を探す"],
            Message::Dry => ["Dry", "无雨", "Sin lluvia", "雨なし"],
            Message::LightRain => ["Light rain", "小雨", "Lluvia ligera", "弱い雨"],
            Message::ModerateRain => ["Moderate rain", "中雨", "Lluvia moderada", "やや強い雨"],
            Message::HeavyRain => ["Heavy rain", "大雨", "Lluvia intensa", "強い雨"],
            Message::Flight => ["Flight", "航班", "Vuelo", "便名"],
            Message::From => ["From", "出发地", "Origen", "出発地"],
            Message::To => ["To", "目的地", "Destino", "目的地"],
            Message::Aircraft => ["Aircraft", "机型", "Avión", "機種"],
            Message::Altitude => ["Altitude", "高度", "Altitud", "高度"],
            Message::Speed => ["Speed", "速度", "Velocidad", "速度"],
            Message::LocalTime => ["Local time", "当地时间", "Hora local", "現地時刻"],
            Message::Raining => ["Raining", "正在下雨", "Está lloviendo", "雨が降っています"],
            Message::Snowfall => [
                "Snowfall",
                "开始下雪",
                "Empieza a nevar",
                "雪が降り始めました",
            ],
            Message::Clearing => [
                "Clearing after rain",
                "雨后转晴",
                "Despeja tras la lluvia",
                "雨上がりの晴れ間",
            ],
            Message::Wind => [
                "Wind picking up",
                "风力增强",
                "Aumenta el viento",
                "風が強まっています",
            ],
            Message::Rain => ["Rain", "雨", "Lluvia", "雨"],
            Message::RainStopped => ["Rain stopped", "雨停了", "Dejó de llover", "雨がやみました"],
            Message::RainIncreasing => [
                "Rain picking up",
                "雨势增强",
                "Llueve más fuerte",
                "雨が強まっています",
            ],
            Message::RainEasing => [
                "Rain easing",
                "雨势减弱",
                "Disminuye la lluvia",
                "雨が弱まっています",
            ],
            Message::SteadyRain => [
                "Steady rain",
                "雨势平稳",
                "Lluvia constante",
                "雨の強さに変化なし",
            ],
            Message::Earlier => ["Earlier", "此前", "Antes", "前回"],
            Message::SameTime => [
                "Within a minute of yesterday",
                "与昨天相差不到 1 分钟",
                "A menos de un minuto de ayer",
                "昨日との差は1分未満",
            ],
            Message::Sunrise => ["Sunrise", "日出", "Amanecer", "日の出"],
            Message::Daylight => ["Daylight", "白昼时长", "Horas de luz", "昼の長さ"],
            Message::Traffic => ["River traffic", "船只通行", "Tráfico fluvial", "船舶の通航"],
            Message::Reason => ["Reason", "事由", "Motivo", "理由"],
            Message::Vessel => ["Vessel", "通行船舶", "Barco", "通航船舶"],
            Message::Direction => ["Direction", "航行方向", "Dirección", "進行方向"],
            Message::Upriver => ["Upriver", "向上游", "Río arriba", "上流へ"],
            Message::Downriver => ["Downriver", "向下游", "Río abajo", "下流へ"],
            Message::BridgeLift => [
                "Bridge lift",
                "桥面开启",
                "Se abre el puente",
                "橋が開きます",
            ],
            Message::NextLow => ["Next low", "下次低潮", "Bajamar", "次の干潮"],
            Message::NextHigh => ["Next high", "下次高潮", "Pleamar", "次の満潮"],
            Message::Range => ["Range", "潮差", "Amplitud", "潮差"],
            Message::TideFalling => ["Tide falling", "正在退潮", "Baja la marea", "引き潮"],
            Message::TideRising => ["Tide rising", "正在涨潮", "Sube la marea", "上げ潮"],
            Message::Train => ["Train", "列车", "Tren", "列車"],
            Message::FirstTrain => ["First train", "下次首班", "Primer tren", "次の始発"],
            Message::LastTrain => ["Last train", "末班车", "Último tren", "終電"],
            Message::Event => ["Event", "事件", "Evento", "イベント"],
            Message::Interval => ["Time gap", "两班间隔", "Intervalo", "運転間隔"],
            Message::DateWithYear => [
                "%b %e, %Y %H:%M %Z",
                "%Y年%-m月%-d日 %H:%M %Z",
                "%d/%m/%Y %H:%M %Z",
                "%Y年%-m月%-d日 %H:%M %Z",
            ],
            Message::DateFormat => [
                "%b %e, %H:%M %Z",
                "%-m月%-d日 %H:%M %Z",
                "%d/%m %H:%M %Z",
                "%-m月%-d日 %H:%M %Z",
            ],
        };
        translations[self as usize]
    }

    pub fn place_name<'a>(self, place: &'a avesd_events::Place) -> &'a str {
        let names: [&str; 4] = match (place.place.as_str(), place.local_name.as_deref()) {
            ("Kyoto, Japan", Some("京都")) => ["Kyoto", "京都", "Kioto", "京都"],
            ("Lisbon, Portugal", Some("里斯本")) => ["Lisbon", "里斯本", "Lisboa", "リスボン"],
            ("London, United Kingdom", Some("伦敦")) => ["London", "伦敦", "Londres", "ロンドン"],
            ("Port of Saint-Malo", Some("圣马洛")) => {
                ["Saint-Malo", "圣马洛", "Saint-Malo", "サン・マロ"]
            }
            ("Singapore", Some("新加坡")) => ["Singapore", "新加坡", "Singapur", "シンガポール"],
            ("Tower Bridge, London", Some("伦敦塔桥")) => [
                "Tower Bridge",
                "伦敦塔桥",
                "Puente de la Torre",
                "タワーブリッジ",
            ],
            ("Ueno Station, Tokyo", Some("东京")) => {
                ["Ueno Station", "东京", "Estación de Ueno", "上野駅"]
            }
            _ => return place.place.split(',').next().unwrap_or_default(),
        };
        names[self as usize]
    }

    pub fn daylight(self, minutes: u16) -> String {
        let (hours, minutes) = (minutes / 60, minutes % 60);
        match self {
            Self::English | Self::Spanish => format!("{hours} h {minutes} min"),
            Self::Chinese => format!("{hours}小时{minutes}分钟"),
            Self::Japanese => format!("{hours}時間{minutes}分"),
        }
    }

    pub fn sunrise_delta(self, minutes: u32, earlier: bool) -> String {
        match (self, earlier) {
            (Self::English, true) => format!("{minutes} min earlier than yesterday"),
            (Self::English, false) => format!("{minutes} min later than yesterday"),
            (Self::Chinese, true) => format!("比昨天早 {minutes} 分钟"),
            (Self::Chinese, false) => format!("比昨天晚 {minutes} 分钟"),
            (Self::Spanish, true) => format!("{minutes} min antes que ayer"),
            (Self::Spanish, false) => format!("{minutes} min después que ayer"),
            (Self::Japanese, true) => format!("昨日より{minutes}分早め"),
            (Self::Japanese, false) => format!("昨日より{minutes}分遅め"),
        }
    }
}

pub enum Message {
    TrackAircraft,
    SunPath,
    BridgeSchedule,
    BridgeStatus,
    TideChart,
    Weather,
    BridgeMap,
    StationMap,
    StationSearch,
    Dry,
    LightRain,
    ModerateRain,
    HeavyRain,
    Flight,
    From,
    To,
    Aircraft,
    Altitude,
    Speed,
    LocalTime,
    Raining,
    Snowfall,
    Clearing,
    Wind,
    Rain,
    RainStopped,
    RainIncreasing,
    RainEasing,
    SteadyRain,
    Earlier,
    SameTime,
    Sunrise,
    Daylight,
    Traffic,
    Reason,
    Vessel,
    Direction,
    Upriver,
    Downriver,
    BridgeLift,
    NextLow,
    NextHigh,
    Range,
    TideFalling,
    TideRising,
    Train,
    FirstTrain,
    LastTrain,
    Event,
    DateFormat,
    DateWithYear,
    Interval,
}
