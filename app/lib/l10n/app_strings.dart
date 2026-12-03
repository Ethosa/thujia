import 'package:vpn_mastery/services/ping_service.dart';

enum AppLocale { ru, en }

class AppStrings {
  AppStrings(this.locale);
  final AppLocale locale;
  bool get isRu => locale == AppLocale.ru;

  String get appName => 'Thujia';
  String get connect => isRu ? 'Подключить' : 'Connect';
  String get disconnect => isRu ? 'Отключить' : 'Disconnect';
  String get connecting => isRu ? 'Подключение…' : 'Connecting…';
  String get connectTimeout => isRu
      ? 'Не удалось подключиться вовремя. Попробуйте другой сервер.'
      : 'Connection timed out. Try another server.';
  String get reconnecting => isRu ? 'Переподключение…' : 'Reconnecting…';
  String get tunnelDropped => isRu
      ? 'Туннель оборвался. Не удалось восстановить соединение.'
      : 'The tunnel dropped. Could not restore the connection.';
  String get connected => isRu ? 'Подключено' : 'Connected';
  String get vpnOff => isRu ? 'VPN выключен' : 'VPN is off';
  String get vpnOn => isRu ? 'VPN включён' : 'VPN is on';
  String get pickServerBelow =>
      isRu ? 'Выберите сервер в списке ниже' : 'Pick a server below';
  String get pickServer => isRu ? 'Выберите сервер' : 'Pick a server';
  String get unnamedServer => isRu ? 'Сервер' : 'Server';
  String get mySubscription => isRu ? 'Моя подписка' : 'My subscription';
  String get subscriptionCaption => isRu ? 'Подписка' : 'Subscription';
  String get error => isRu ? 'Ошибка' : 'Error';
  String get subscriptions => isRu ? 'Подписки' : 'Subscriptions';
  String get addSubscription => isRu ? 'Добавить подписку' : 'Add subscription';
  String get subscriptionUrl =>
      isRu ? 'Ссылка на подписку' : 'Subscription URL';
  String get pasteUrlHint =>
      isRu ? 'Вставьте ссылку подписки' : 'Paste a subscription URL';
  String get add => isRu ? 'Добавить' : 'Add';
  String get update => isRu ? 'Обновить' : 'Refresh';
  String subsUpdateFailed(int n) => isRu
      ? (n == 1
            ? 'Не удалось обновить 1 подписку'
            : 'Не удалось обновить $n подписок')
      : (n == 1
            ? 'Could not update 1 subscription'
            : 'Could not update $n subscriptions');
  String get updateAll => isRu ? 'Обновить все' : 'Refresh all';
  String subscriptionRefreshTitle(String name) =>
      isRu ? 'Обновление «$name»' : 'Updating “$name”';
  String get subscriptionRefreshAdded => isRu ? 'Добавятся' : 'Added';
  String get subscriptionRefreshRemoved => isRu ? 'Удалятся' : 'Removed';
  String get subscriptionRefreshUnchanged =>
      isRu ? 'Без изменений' : 'Unchanged';
  String get subscriptionRefreshApply => isRu ? 'Применить' : 'Apply';
  String get subscriptionRefreshCancel => isRu ? 'Отмена' : 'Cancel';
  String get subscriptionRefreshNoChanges =>
      isRu ? 'Изменений нет' : 'No changes';
  String get subscriptionRefreshRemovedWarning => isRu
      ? 'Серверы будут удалены. Проверь список перед применением.'
      : 'Servers will be removed. Review the list before applying.';
  String get subscriptionRefreshAutoConfirm =>
      isRu ? 'Автоподтверждение обновления' : 'Auto-confirm updates';
  String get subscriptionRefreshAutoConfirmHint => isRu
      ? 'Применять изменения подписки без запроса'
      : 'Apply subscription changes without asking';
  String subscriptionRefreshProgress(String name) =>
      isRu ? 'Обновление «$name»…' : 'Updating “$name”…';
  String subscriptionRefreshMore(int n) => isRu ? 'и ещё $n' : 'and $n more';
  String get delete => isRu ? 'Удалить' : 'Delete';
  String get rename => isRu ? 'Переименовать' : 'Rename';
  String get settings => isRu ? 'Настройки' : 'Settings';
  String get smartConnect => isRu ? 'Умное подключение' : 'Smart connection';
  String get smartConnectHint => isRu
      ? 'Сам выбирает сервер и транспорт; при включённой проверке — проверяет туннель'
      : 'Picks the server and transport; verifies the tunnel when that check is on';
  String get smartConnectOnLaunch =>
      isRu ? 'Подключаться при запуске' : 'Connect on launch';
  String get smartConnectOnLaunchHint => isRu
      ? 'После старта приложения сразу запускает умное подключение'
      : 'Starts Smart connection when the app launches';
  String get launchConnectPolicy =>
      isRu ? 'Когда подключаться' : 'When to connect';
  String get launchConnectNever => isRu ? 'Никогда' : 'Never';
  String get launchConnectNeverHint => isRu
      ? 'Только вручную или с плитки / трея'
      : 'Only by hand, Quick Settings tile, or tray';
  String get launchConnectAlways =>
      isRu ? 'Всегда при запуске' : 'Always on launch';
  String get launchConnectAlwaysHint => isRu
      ? 'После старта приложения сразу умное подключение'
      : 'Starts Smart connection when the app launches';
  String get launchConnectAway =>
      isRu ? 'Вне домашнего Wi‑Fi' : 'Away from home Wi‑Fi';
  String get launchConnectAwayHint => isRu
      ? 'На сотовой сети и чужом Wi‑Fi. Домашний SSID — без VPN'
      : 'On cellular and other Wi‑Fi. Home SSID stays direct';
  String get homeWifiTitle => isRu ? 'Домашний Wi‑Fi' : 'Home Wi‑Fi';
  String get homeWifiHint => isRu
      ? 'Имена сетей (SSID), где VPN не поднимать автоматически'
      : 'Network names (SSID) where auto-connect stays off';
  String get homeWifiAdd => isRu ? 'Добавить SSID' : 'Add SSID';
  String get homeWifiMarkCurrent =>
      isRu ? 'Эта сеть — домашняя' : 'This network is home';
  String homeWifiCurrent(String ssid) => isRu ? 'Сейчас: $ssid' : 'Now: $ssid';
  String get homeWifiUnknown => isRu
      ? 'SSID недоступен (нужно разрешение геолокации или введите имя вручную)'
      : 'SSID unavailable (location permission or type the name)';
  String get homeWifiNotWifi => isRu ? 'Сейчас не Wi‑Fi' : 'Not on Wi‑Fi';
  String get homeWifiEmpty => isRu
      ? 'Список пуст — политика ведёт себя как «всегда»'
      : 'Empty list — same as Always';
  String get alwaysOnVpn => isRu ? 'VPN всегда включён' : 'Always-on VPN';
  String get alwaysOnVpnHint => isRu
      ? 'Системная настройка Android: туннель после перезагрузки. Honor: Настройки → Ещё подключения → VPN → Thujia → Всегда включён.'
      : 'Android system setting so the tunnel survives reboot. Honor: Settings → More connections → VPN → Thujia → Always-on.';
  String get alwaysOnVpnOpen =>
      isRu ? 'Открыть системные VPN' : 'Open system VPN settings';
  String get killSwitch =>
      isRu ? 'Блокировать трафик без VPN' : 'Block traffic without VPN';
  String get killSwitchHint => isRu
      ? 'Если туннель оборвётся, Android не выпустит трафик в обход. Для полной блокировки включите ещё Always-on VPN и «Блокировать соединения без VPN».'
      : 'If the tunnel drops, Android will not let traffic bypass it. For full lockdown also enable Always-on VPN and "Block connections without VPN".';
  String get killSwitchLimited => isRu
      ? 'Для AWG и TrustTunnel приложение не может включить блокировку само — нужен Always-on VPN + «Блокировать соединения без VPN».'
      : 'For AWG and TrustTunnel the app cannot enforce blocking itself — enable Always-on VPN + "Block connections without VPN".';
  String get killSwitchOn => isRu ? 'Kill switch включён' : 'Kill switch on';
  String get killSwitchOff => isRu ? 'Kill switch выключен' : 'Kill switch off';
  String get killSwitchSystem =>
      isRu ? 'Системная блокировка' : 'System lockdown';
  String get killSwitchSystemHint => isRu
      ? 'Always-on VPN + «Блокировать соединения без VPN» в настройках Android. Это переживает перезагрузку и убийство приложения.'
      : 'Always-on VPN + "Block connections without VPN" in Android settings. Survives reboot and app kills.';
  String get checkConnection =>
      isRu ? 'Проверить соединение' : 'Check connection';
  String get leakTitle => isRu ? 'Проверка соединения' : 'Connection check';
  String get leakChecking => isRu
      ? 'Проверяем IP, DNS и IPv6 через туннель…'
      : 'Checking IP, DNS and IPv6 through the tunnel…';
  String get leakOk => isRu ? 'Соединение защищено' : 'Connection looks safe';
  String get leakWarning =>
      isRu ? 'Есть что проверить' : 'Some checks need attention';
  String get leakRisk => isRu ? 'Возможна утечка' : 'Possible leak';
  String get leakTimedOut => isRu
      ? 'Проверка не ответила за 15 секунд. Попробуйте ещё раз.'
      : 'The check did not answer within 15 seconds. Try again.';
  String get leakNoTunnelData => isRu
      ? 'Локальный SOCKS туннеля не ответил — выходной IP проверить не удалось.'
      : 'The tunnel local SOCKS did not answer, so the exit IP could not be checked.';
  String get leakUnavailable =>
      isRu ? 'Не удалось проверить' : 'Could not verify';
  String get leakVpnIp => isRu ? 'IP через VPN' : 'VPN IP';
  String get leakRealIp => isRu ? 'Ваш реальный IP' : 'Your real IP';
  String get leakCountry => isRu ? 'Страна выхода' : 'Exit country';
  String get leakDns => isRu ? 'DNS-резолвер' : 'DNS resolver';
  String get leakDnsDirect => isRu ? 'DNS без VPN' : 'DNS without VPN';
  String get leakIpv6 => isRu ? 'IPv6' : 'IPv6';
  String get leakIpv6None => isRu ? 'не обнаружен' : 'not detected';
  String get leakRetry => isRu ? 'Проверить снова' : 'Check again';
  String get leakNeedVpn =>
      isRu ? 'Сначала подключите VPN' : 'Connect the VPN first';
  String get leakUnavailableValue =>
      isRu ? 'не удалось определить' : 'unavailable';
  String get leakSameIp => isRu
      ? 'IP не изменился — трафик может идти мимо VPN'
      : 'The IP did not change — traffic may bypass the VPN';
  String get leakCountryMismatch => isRu
      ? 'Страна выхода не совпадает с меткой сервера'
      : 'The exit country differs from the server label';
  String get leakIpv6Reachable => isRu
      ? 'IPv6 доступен, хотя IPv6 в туннеле выключен'
      : 'IPv6 works even though it is disabled in the tunnel';
  String get leakDnsSame => isRu
      ? 'DNS совпадает с прямым — проверьте DNS-настройки'
      : 'DNS matches the direct path — check DNS settings';
  String get leakNote => isRu
      ? 'Проверка идёт через текущий туннель. Для полной защиты включите Always-on VPN и «Блокировать соединения без VPN».'
      : 'This check runs through the current tunnel. For full protection enable Always-on VPN and "Block connections without VPN".';
  String get leakTunOnly => isRu
      ? 'Этот движок работает только через TUN: реальный IP снаружи приложение прочитать не может.'
      : 'This engine is TUN-only: the app cannot read your real ISP IP from outside the tunnel.';
  String get smartConnectAdvancedHint => isRu
      ? 'Для обычного использования достаточно тумблера выше'
      : 'The switch above is enough for everyday use';
  String get smartVerifyTunnel =>
      isRu ? 'Проверять туннель' : 'Verify the tunnel';
  String get smartVerifyTunnelHint => isRu
      ? 'После подъёма VPN проверить, что сайт открывается через узел'
      : 'After the VPN comes up, check that a site loads through the node';
  String get smartThoroughProbe =>
      isRu ? 'Полная проба сети' : 'Thorough network probe';
  String get smartThoroughProbeHint => isRu
      ? 'Определяет captive portal, DPI и блокировку UDP'
      : 'Detects captive portals, DPI, and UDP blocking';
  String get smartPreferWinner =>
      isRu ? 'Помнить удачный сервер' : 'Remember last working server';
  String get smartPreferWinnerHint => isRu
      ? 'В этой сети сначала пробовать прошлый успешный узел'
      : 'In this network, try the last successful node first';
  String get smartStrictVerify =>
      isRu ? 'Строгая проверка туннеля' : 'Strict tunnel check';
  String get smartStrictVerifyHint => isRu
      ? 'Всегда требуется HTTPS через туннель (204). Выкл. не ослабляет умное подключение.'
      : 'Always requires HTTPS through the tunnel (204). Off does not weaken Smart connection.';
  String get smartMaxStarts =>
      isRu ? 'Попыток подключения' : 'Connection attempts';
  String smartMaxStartsHint(int n) => isRu ? 'Сейчас: $n' : 'Currently: $n';
  String get smartShortlist =>
      isRu ? 'Кандидатов в шортлисте' : 'Shortlist size';
  String smartShortlistHint(int n) => isRu ? 'Сейчас: $n' : 'Currently: $n';
  String get smartConnectPingDisabledHint => isRu
      ? 'Выбор сервера делает умное подключение'
      : 'Smart connection picks the server';
  String get smartConnectCaptive => isRu
      ? 'Нужно войти в сеть Wi‑Fi (captive portal), затем подключиться снова.'
      : 'Sign in to this Wi‑Fi network (captive portal), then connect again.';
  String get smartConnectOffline => isRu
      ? 'Нет доступа в интернет. Проверьте сеть и попробуйте снова.'
      : 'No internet access. Check the network and try again.';
  String get smartConnectNoCandidates => isRu
      ? 'Нет подходящих серверов для умного подключения.'
      : 'No eligible servers for Smart connection.';
  String get smartConnectVerifyFailed => isRu
      ? 'Туннель поднялся, но трафик через него не идёт.'
      : 'The tunnel came up, but traffic is not going through it.';
  String get smartConnectAllFailed => isRu
      ? 'Не удалось подключить ни один сервер. Попробуйте вручную.'
      : 'Could not connect to any server. Try one manually.';
  String smartConnectIdleBody({required bool verifyTunnel}) => verifyTunnel
      ? (isRu
            ? 'Сам выберет сервер и транспорт, затем проверит туннель.'
            : 'Picks the server and transport, then verifies the tunnel.')
      : (isRu
            ? 'Сам выберет сервер и транспорт (проверка туннеля выключена).'
            : 'Picks the server and transport (tunnel verify is off).');
  String get smartConnectAutoNode => isRu
      ? 'Сервер выбирается автоматически'
      : 'The server is chosen automatically';
  String smartConnectShowList(int n) =>
      isRu ? 'Показать список · $n' : 'Show list · $n';
  String smartConnectHideList(int n) =>
      isRu ? 'Скрыть список · $n' : 'Hide list · $n';
  String get smartConnectNav => isRu ? 'Умное подключение' : 'Smart connection';
  String connectLogProbing(String detail) =>
      isRu ? 'Проверка сети… $detail' : 'Checking the network… $detail';
  String get connectLogProbeOk =>
      isRu ? 'Сеть доступна' : 'Network is reachable';
  String connectLogPicked(String name, String detail) =>
      isRu ? 'Выбран $name ($detail)' : 'Picked $name ($detail)';
  String get connectLogVerifying => isRu
      ? 'Проверяем, что трафик идёт через туннель…'
      : 'Checking that traffic goes through the tunnel…';
  String get connectLogVerified => isRu
      ? 'Трафик идёт через туннель'
      : 'Traffic is going through the tunnel';
  String get connectStepProbe => isRu ? 'Проба' : 'Probe';
  String get connectStepPick => isRu ? 'Сервер' : 'Server';
  String get connectStepVerify => isRu ? 'Туннель' : 'Tunnel';
  String get connectHeadlineProbe =>
      isRu ? 'Проверка сети…' : 'Checking network…';
  String get connectHeadlinePick =>
      isRu ? 'Выбор сервера…' : 'Picking a server…';
  String get connectHeadlineVerify =>
      isRu ? 'Проверка туннеля…' : 'Verifying tunnel…';
  String get autoPing => isRu ? 'Автопинг' : 'Auto-ping';
  String get autoPingHint => isRu
      ? 'Пока приложение открыто — не при запуске'
      : 'While the app is open — not at launch';
  String get autoPingInterval => isRu ? 'Как часто' : 'How often';
  String get autoPingIntervalHint => isRu
      ? 'Периодически обновлять задержку серверов'
      : 'Refresh server latency on a schedule';
  String autoPingEvery(int seconds) => switch (seconds) {
    15 => isRu ? 'Каждые 15 секунд' : 'Every 15 seconds',
    30 => isRu ? 'Каждые 30 секунд' : 'Every 30 seconds',
    60 => isRu ? 'Каждую минуту' : 'Every minute',
    120 => isRu ? 'Каждые 2 минуты' : 'Every 2 minutes',
    300 => isRu ? 'Каждые 5 минут' : 'Every 5 minutes',
    _ => isRu ? 'Каждые $seconds с' : 'Every $seconds s',
  };
  String get measureServerSpeed => isRu ? 'Скорость серверов' : 'Server speed';
  String get measureServerSpeedHint => isRu
      ? 'Скачивать 1 МБ через тот же VPN-путь (метод «Через сайт»), Мбит/с'
      : 'Download 1 MB through the same VPN path (Through site), Mbit/s';
  String get speedUnit => isRu ? 'Мбит/с' : 'Mbit/s';
  String get sortMode => isRu ? 'Сортировка' : 'Sort';
  String get sortAsSubscription =>
      isRu ? 'Как в подписке' : 'As in subscription';
  String get sortByCountry => isRu ? 'По странам' : 'By country';
  String get sortByPing => isRu ? 'Низкий пинг' : 'Low ping';
  String get language => isRu ? 'Язык' : 'Language';
  String get languageRu => 'Русский';
  String get languageEn => 'English';
  String get pingNow => isRu ? 'Пинг' : 'Ping';
  String get groupLowest => isRu ? 'Лучший' : 'Lowest';
  String get groupBalance => isRu ? 'Баланс' : 'Balance';
  String get groupLowestHint => isRu
      ? 'Самый низкий пинг среди проверенных серверов'
      : 'Lowest latency among verified servers';
  String get groupBalanceHint => isRu
      ? 'Ротация проверенных серверов при переподключении'
      : 'Rotate verified servers on reconnect';
  String get groupNeedsPing => isRu
      ? 'Сначала пропингуйте серверы — нужен свежий рабочий результат'
      : 'Ping servers first — a fresh working result is required';
  String get groupEmpty => isRu
      ? 'В этой группе нет доступных серверов'
      : 'No available servers in this group';
  String get groupTypeSelect => isRu ? 'Выбор' : 'Select';
  String get groupTypeAuto => isRu ? 'Авто' : 'Auto';
  String get groupTypeFallback => 'Fallback';
  String get groupTypeBalance => isRu ? 'Баланс' : 'Balance';
  String groupMembers(int count) => isRu ? '$count серверов' : '$count servers';
  String get groupSelectMember => isRu ? 'Выберите сервер' : 'Choose a server';
  String get groupFromSubscription =>
      isRu ? 'Группа из подписки' : 'Group from subscription';
  String get pointsTitle => isRu ? 'Как считаются баллы' : 'How points work';
  String get pointsSummary => isRu
      ? 'Пинг, протокол, страна и история · максимум 21'
      : 'Ping, protocol, country and history · max 21';
  String get pointsFootnote => isRu
      ? '1 балл ≈ 35 мс форы при автовыборе. Туннель всё равно проверяется перед подключением.'
      : '1 point ≈ 35 ms of head start when picking. The tunnel is still verified before connecting.';
  String get pointsPing => isRu ? 'Пинг' : 'Ping';
  String get pointsProtocol => isRu ? 'Протокол' : 'Protocol';
  String get pointsCountry => isRu ? 'Страна' : 'Country';
  String get pointsHistory => isRu ? 'История' : 'History';
  String get pointsModern => isRu ? 'Современный' : 'Modern';
  String get pointsFavorite => isRu ? 'Любимый' : 'Favorite';
  String get pointsSelected => isRu ? 'Выбранная' : 'Selected';
  String get pointsFavoriteF => isRu ? 'Любимая' : 'Favorite';
  String get pointsReliability => isRu ? 'Надёжность' : 'Reliability';
  String get pointsHistoryHint => isRu
      ? 'Старые результаты слабеют на 50% за 14 дней — сервер может восстановиться.'
      : 'Old results fade by 50% every 14 days, so a server can recover.';
  String get pointsHigher => isRu
      ? 'Чем выше балл, тем вероятнее сервер выберет Smart Connect.'
      : 'Higher points make Smart Connect more likely to pick the server.';
  String get timeout => '—';
  String get emptySubs => isRu ? 'Пока нет подписок' : 'No subscriptions yet';
  String get noNodes =>
      isRu ? 'В подписке нет поддерживаемых серверов' : 'No supported servers';
  String get noNodesEmpty => isRu
      ? 'Добавьте подписку, чтобы увидеть серверы'
      : 'Add a subscription to see servers';
  String get firstRunTitle =>
      isRu ? 'Сначала добавьте подписку' : 'Add a subscription first';
  String get firstRunBody => isRu
      ? 'Вставьте ссылку на подписку или отсканируйте QR-код. Thujia использует только добавленные вами серверы.'
      : 'Paste a subscription link or scan a QR code. Thujia only uses servers you add.';
  String get firstRunVpnNote => isRu
      ? 'При первом подключении Android запросит разрешение на VPN.'
      : 'Android will ask for VPN permission the first time you connect.';
  String get firstRunVpnNoteDesktop => isRu
      ? 'Для работы VPN Windows может запросить права администратора.'
      : 'Windows may ask for Administrator access to start the VPN.';
  String get firstRunVpnNoteLinux => isRu
      ? 'Пакеты .deb и Arch .pkg уже дают sing-box права TUN. AppImage и папка — с CAP_NET_ADMIN или от root.'
      : 'The .deb and Arch .pkg already give sing-box TUN rights. AppImage and the folder build need CAP_NET_ADMIN or root.';
  String get afterImportHint => isRu
      ? 'Выберите сервер ниже и нажмите Подключить'
      : 'Pick a server below and tap Connect';
  String get afterImportHintDesktop => isRu
      ? 'Выберите сервер в таблице и нажмите Подключить'
      : 'Pick a server in the table and click Connect';
  String get vpnPermissionTitle => isRu ? 'Разрешение VPN' : 'VPN permission';
  String get vpnPermissionBody => isRu
      ? 'Android покажет системный запрос. Разрешите VPN, чтобы подключиться к выбранному серверу.'
      : 'Android will show a system prompt. Allow the VPN to connect to the selected server.';
  String get vpnPermissionContinue => isRu ? 'Продолжить' : 'Continue';
  String get experimentalBadge => isRu ? 'Тест' : 'Test';
  String get experimentalHint => isRu
      ? 'Может не заработать на этом телефоне. AWG часто tx>0 rx=0.'
      : 'May not work on this phone. AWG often shows tx>0 rx=0.';
  String get experimentalHintDesktop => isRu
      ? 'Может не заработать на этом компьютере'
      : 'May not work on this PC';
  String get mtprotoBadge => 'Telegram';
  String get badgeNotClient => isRu ? 'Серверная ссылка' : 'Server link';
  String get badgeCantConnect => isRu ? 'Недоступен' : 'Unavailable';
  String get badgeIncomplete => isRu ? 'Неполная ссылка' : 'Incomplete';
  String get badgeWrongCore => isRu ? 'Смените режим' : 'Change mode';
  String get aboutLicenses => isRu ? 'Лицензии' : 'Licenses';
  String get aboutLicenseMieru => 'Mieru · GPL-3.0';
  String get aboutLicenseQwdtt => 'qWDTT · GPL-3.0';
  String get aboutLicenseCsqtt => 'CSQTT · PolyForm Noncommercial 1.0.0';
  String get aboutLicenseOpenflux => 'OpenFlux · GPL-3.0';
  String get aboutLicenseMihomo => 'Mihomo · GPL-3.0';
  String get noNodeSelected => isRu ? 'Сервер не выбран' : 'No server selected';
  String get permissionDenied =>
      isRu ? 'Нужно разрешение VPN' : 'VPN permission required';
  String get settingsNotifications => isRu ? 'Уведомления' : 'Notifications';
  String get settingsNotificationsOn => isRu
      ? 'Разрешены — статус VPN в шторке'
      : 'Allowed — VPN status in the tray';
  String get settingsNotificationsOff => isRu
      ? 'Выключены — статус VPN в шторке не виден'
      : 'Off — VPN status will not appear in the tray';
  String get friendlyError => isRu
      ? 'Не удалось подключиться. Попробуйте другой сервер.'
      : 'Could not connect. Try another server.';
  String get invalidSubscriptionUrl => isRu
      ? 'Введите ссылку, которая начинается с http:// или https://'
      : 'Enter a link that starts with http:// or https://';
  String get subscriptionLoadFailed => isRu
      ? 'Не удалось загрузить подписку. Проверьте ссылку и интернет.'
      : 'Could not load the subscription. Check the link and your connection.';
  String get invalidSubscriptionData => isRu
      ? 'Не удалось прочитать подписку'
      : 'Could not read the subscription';
  String get nameHint => isRu ? 'Название' : 'Name';
  String get cancel => isRu ? 'Отмена' : 'Cancel';
  String get save => isRu ? 'Сохранить' : 'Save';
  String get current => isRu ? 'Текущая' : 'Current';
  String get chooseSubscription => isRu ? 'Выбрать' : 'Select';

  String get pingMethod => isRu ? 'Метод пинга' : 'Ping method';
  String get pingMethodTcp => isRu ? 'До сервера' : 'To server';
  String get pingMethodThrough => isRu ? 'Через сайт' : 'Through site';
  String get pingMethodHint => isRu
      ? 'Как проверять задержку серверов'
      : 'How to measure server latency';
  String get pingMethodTcpHint => isRu
      ? 'Только открыт ли порт. Не значит, что VPN работает'
      : 'Only checks if the port is open — not that the VPN works';
  String get pingMethodThroughHint => isRu
      ? 'Задержка до сайта через узел (как реальный трафик)'
      : 'Latency to a site through the node (real traffic path)';
  String get pingTestUrl => isRu ? 'Сайт для проверки' : 'Test website';
  String get pingTestUrlHint => isRu
      ? 'Пинг — это время ответа этого сайта через туннель ноды'
      : 'Ping is how long this site takes to answer through the node’s tunnel';
  String get pingTestUrlCustom => isRu ? 'Свои ссылки' : 'My links';
  String get pingTestUrlPresets => isRu ? 'Готовые сайты' : 'Preset sites';
  String get pingTestUrlAdd => isRu ? 'Добавить ссылку' : 'Add a link';
  String get pingTestUrlAddHint => isRu
      ? 'https://instagram.com  или  t.me'
      : 'https://instagram.com  or  t.me';

  String get allCountries => isRu ? 'Все страны' : 'All countries';
  String get filterCountry => isRu ? 'Страна' : 'Country';
  String get filters => isRu ? 'Фильтры' : 'Filters';
  String get protocol => isRu ? 'Протокол' : 'Protocol';
  String get allProtocols => isRu ? 'Все' : 'All';
  String get protocolFilterAny => isRu ? 'Любые протоколы' : 'Any protocols';
  String get protocolFilterOnly => isRu ? 'Только выбранные' : 'Only selected';
  String get protocolFilterExcept => isRu ? 'Все кроме' : 'All except';
  String protocolFilterExceptList(String names) =>
      isRu ? 'Кроме $names' : 'Except $names';
  String get latency => isRu ? 'Задержка' : 'Latency';
  String get latencyAll => isRu ? 'Все' : 'All';
  String get latencyLt100 => '<100';
  String get latencyLt200 => '<200';
  String get latencyLt300 => '<300';
  String get latencyAlive => isRu ? 'Отвечает' : 'Responds';
  String get latencyDead => isRu ? 'Не отвечает' : 'No reply';
  String get noMatchingServers =>
      isRu ? 'Нет серверов по фильтрам' : 'No servers match filters';

  String get appBypassOff => isRu ? 'Приложения через VPN' : 'Apps use the VPN';
  String get appBypassExclude =>
      isRu ? 'Выбранные — без VPN' : 'Selected apps bypass VPN';
  String get appBypassInclude =>
      isRu ? 'Только выбранные — через VPN' : 'Only selected apps use VPN';
  String get appBypassPick => isRu ? 'Выбрать приложения' : 'Choose apps';
  String get appBypassPickWindows =>
      isRu ? 'Выбрать процессы' : 'Choose processes';
  String get appBypassAddProcess => isRu ? 'Добавить .exe' : 'Add .exe';
  String get appBypassAddProcessHint => isRu
      ? 'Имя файла, например chrome.exe'
      : 'File name, for example chrome.exe';
  String get appBypassHint => isRu
      ? 'Выберите, какие приложения используют VPN'
      : 'Choose which apps use the VPN';
  String get searchApps => isRu ? 'Поиск' : 'Search';
  String get noApps => isRu ? 'Приложения не найдены' : 'No apps found';
  String appsListed(int n) => isRu ? 'Показано: $n' : 'Shown: $n';
  String get appBypassSearchHint => isRu
      ? 'Не нашли приложение? Попробуйте другое название или добавьте .exe'
      : 'Can’t find an app? Try another name or add its .exe';

  String get geoRoute => isRu ? 'Обход по странам' : 'Country bypass';
  String get geoRouteHint => isRu
      ? 'Сайты выбранных стран открываются без VPN'
      : 'Sites from selected countries bypass the VPN';
  String get geoRouteOff => isRu ? 'Нет' : 'Off';
  String get geoRouteManage => isRu ? 'Управлять наборами' : 'Manage sets';
  String get geoRouteManageHint =>
      isRu ? 'Страны и списки доменов' : 'Countries and domain lists';
  String get geoRouteAdd => isRu ? 'Добавить набор' : 'Add set';
  String get geoRouteEdit => isRu ? 'Изменить набор' : 'Edit set';
  String get geoRouteDomains => isRu ? 'Домены' : 'Domains';
  String get geoRouteDomainsHint => isRu
      ? 'По одному в строке: yandex.ru или *.vk.com'
      : 'One per line: yandex.ru or *.vk.com';
  String get geoRouteCountry => isRu ? 'Страна / флаг' : 'Country / flag';
  String get geoRouteName => isRu ? 'Название' : 'Name';
  String get geoRouteReset =>
      isRu ? 'Сбросить к стандартному' : 'Reset to default';
  String get geoRouteDelete => isRu ? 'Удалить набор' : 'Delete set';
  String get geoRouteEmpty => isRu ? 'Нет доменов' : 'No domains';
  String domainsCount(int n) => isRu ? 'Доменов: $n' : 'Domains: $n';

  String get geodataTitle => isRu ? 'GeoData' : 'GeoData';
  String get geodataHintShort => isRu
      ? 'sing-box: базы RU в приложении. Xray на телефоне: список доменов, без geosite.dat (~90 МБ не нужен). На ПК Xray может скачать geoip/geosite.'
      : 'sing-box: Russia rule-sets are in the app. Phone Xray: domain suffixes, no geosite.dat (~90 MB not required). Desktop Xray can download geoip/geosite.';
  String get geodataHint => isRu
      ? 'На Android LibXray не читает geosite.dat (ищет /system/bin). Обход RU/IR/CN для Xray — по суффиксам. Файлы .dat полезны на ПК и для Mihomo.'
      : 'Android LibXray does not read geosite.dat (it looks in /system/bin). Xray RU/IR/CN bypass uses suffixes. .dat files help on PC and for Mihomo.';
  String get geodataNotInstalled => isRu
      ? 'Нет файлов — скачайте или импортируйте'
      : 'Missing — download or import';
  String get geodataDownloadXray => isRu
      ? 'Скачать geoip + geosite (~90 МБ)'
      : 'Download geoip + geosite (~90 MB)';
  String geodataDownloadOk(List<String> names) {
    if (names.isEmpty) {
      return isRu
          ? 'geoip.dat и geosite.dat уже установлены'
          : 'geoip.dat and geosite.dat already installed';
    }
    return isRu
        ? 'Скачано: ${names.join(', ')}'
        : 'Downloaded: ${names.join(', ')}';
  }

  String get geodataImportFile =>
      isRu ? 'Импорт файла .dat' : 'Import .dat file';
  String get geodataImportUrl =>
      isRu ? 'Скачать по ссылке' : 'Download from URL';
  String get geodataImportUrlHint => isRu
      ? 'https://…/geoip.dat или geosite.dat'
      : 'https://…/geoip.dat or geosite.dat';
  String geodataImportOk(String name) =>
      isRu ? 'Установлено: $name' : 'Installed: $name';
  String geodataImportFailed(String reason) =>
      isRu ? 'Не удалось импортировать: $reason' : 'Import failed: $reason';
  String get geodataImportCancelled =>
      isRu ? 'Импорт отменён' : 'Import cancelled';

  String get protection => isRu ? 'Блокировка рекламы' : 'Ad blocking';
  String get adblock => isRu ? 'Блокировать рекламу' : 'Block ads';
  String get adblockHint => isRu
      ? 'Режет часть рекламы по DNS и SNI. Chrome DoH и HTTP/3 часто обходят фильтр — это не блокировщик на все сайты. Смена настройки переподключает VPN.'
      : 'Blocks some ads via DNS and SNI. Chrome DoH and HTTP/3 often bypass it — this is not a full ad blocker. Changing this reconnects the VPN.';
  String get adblockHintNativeTun => isRu
      ? 'Это ядро поднимает свой TUN без доменной маршрутизации. Блок рекламы и GeoData здесь не применяются (обход приложений — да).'
      : 'This core uses its own TUN without domain routing. Ad blocking and GeoData do not apply here (app bypass still does).';

  String get bypassHosts => isRu ? 'Домены и IP' : 'Domains and IPs';
  String get bypassHostsHint => isRu
      ? 'По одному в строке. В режиме «Только выбранные» адреса идут через VPN, в остальных режимах — без VPN.'
      : 'One per line. In “Only selected” mode these addresses use the VPN; otherwise they bypass it.';
  String get bypassHostsPlaceholder =>
      'youtube.com\n*.telegram.org\n1.1.1.1\n10.0.0.0/8';
  String hostsSelected(int n) => isRu ? 'Записей: $n' : 'Entries: $n';

  String get settingsConnection => isRu ? 'Подключение' : 'Connection';
  String get settingsPing => isRu ? 'Пинг и сортировка' : 'Ping & sorting';
  String get settingsBypass => isRu ? 'Обход' : 'Split tunnel';
  String get settingsBypassHint =>
      isRu ? 'Приложения, страны и сайты' : 'Apps, countries, and websites';
  String get settingsDisplay => isRu ? 'Отображение' : 'Display';
  String get settingsDisplayHint => isRu ? 'Тема и язык' : 'Theme and language';
  String get settingsDiagnostics => isRu ? 'Диагностика' : 'Diagnostics';
  String get settingsAbout => isRu ? 'О приложении' : 'About';
  String get aboutSectionApp => isRu ? 'Приложение' : 'App';
  String get aboutSectionEngines => isRu ? 'Компоненты VPN' : 'VPN components';
  String get aboutSectionDevice => isRu ? 'Устройство' : 'Device';
  String get aboutVersion => isRu ? 'Версия' : 'Version';
  String get aboutSingbox => 'sing-box';
  String get aboutXray => 'Xray';
  String get aboutMihomo => 'Mihomo';
  String get aboutAwg => 'AmneziaWG';
  String get aboutTrusttunnel => 'TrustTunnel';
  String get aboutOlcrtc => 'olcRTC';
  String get aboutCores => isRu ? 'Доступно' : 'Available';
  String get aboutProtocols => isRu ? 'Протоколы' : 'Protocols';
  String get aboutCorePref => isRu ? 'Режим подключения' : 'Connection mode';
  String get aboutAndroid => 'Android';
  String get aboutDevice => isRu ? 'Модель' : 'Model';
  String get aboutAbi => 'ABI';
  String get aboutMadeBy =>
      isRu ? 'Сделано Ethosa и horanchikk' : 'Made by Ethosa & horanchikk';
  String get licenseLoadFailed => isRu
      ? 'Не удалось открыть текст лицензии'
      : 'Could not open the license text';
  String get diagRefresh => update;
  String get diagClear => isRu ? 'Очистить' : 'Clear';
  String get diagCopy => isRu ? 'Копировать' : 'Copy';
  String get diagShare => shareSubscription;
  String get diagOpenFolder =>
      isRu ? 'Открыть папку с логами' : 'Open logs folder';
  String get diagEmpty => isRu ? 'Журнал пока пуст' : 'The log is empty';
  String get logging => isRu ? 'Логирование' : 'Logging';
  String get diagJournal => isRu ? 'Писать журнал' : 'Write journal';
  String get diagJournalHint => isRu
      ? 'Общий журнал для поиска проблем. Выключенный журнал не пишется вообще'
      : 'Shared journal for troubleshooting. When off nothing is written at all';
  String get diagLevel => isRu ? 'Уровень' : 'Level';
  String get diagLevelErrors => isRu ? 'Ошибки' : 'Errors';
  String get diagLevelNormal => isRu ? 'Обычный' : 'Normal';
  String get diagLevelVerbose => isRu ? 'Подробный' : 'Verbose';
  String get diagLevelHint => isRu
      ? 'Подробный включает отладочные строки ядра и соединений'
      : 'Verbose adds debug lines from the core and connections';
  String get diagLogStateOff => isRu ? 'Журнал выключен' : 'Journal off';
  String diagLogStateOn(String level) =>
      isRu ? 'Уровень: $level' : 'Level: $level';
  String diagCoresCount(int n) => isRu ? '$n движков' : '$n engines';
  String diagCoresMissing(int n) =>
      isRu ? '$n не найдено в сборке' : '$n missing from this build';
  String diagCoresDrifted(int n) =>
      isRu ? '$n версий не совпадает' : '$n versions differ';
  String get diagCores => isRu ? 'Ядра' : 'Engines';
  String get diagCoreMismatch => isRu ? 'НЕ СОВПАДАЕТ' : 'MISMATCH';
  String get diagCoreNoVersion =>
      isRu ? 'версия неизвестна' : 'version unknown';
  String diagCoreDeclared(String v) =>
      isRu ? 'в сборке заявлено $v' : 'build declares $v';
  String diagCoreMissing(String lib) =>
      isRu ? 'нет файла $lib в этой сборке' : '$lib missing from this build';
  String get diagCoreLogs => isRu
      ? 'Логи ядра (уровень каждого движка)'
      : 'Core logs (per-engine level)';
  String get diagCopied => isRu ? 'Скопировано' : 'Copied';
  String get diagShared => isRu ? 'Файл журнала готов' : 'Log file is ready';
  String get diagHint => isRu
      ? 'Приложите этот журнал, если нужна помощь.'
      : 'Attach this log when asking for help.';
  String diagTruncated(int shown, int total) => isRu
      ? 'Показаны последние $shown из $total строк.'
      : 'Showing the last $shown of $total lines.';

  String get denseUi => isRu ? 'Плотный интерфейс' : 'Dense interface';
  String get denseUiHint => isRu
      ? 'Меньше отступов и скруглений: как в редакторе кода'
      : 'Tighter spacing and radii: an editor-like density';

  String get compactMode => isRu ? 'Компактный режим' : 'Compact mode';
  String get compactModeHint => isRu
      ? 'Плотнее карточки и список на главном экране'
      : 'Tighter cards and list on the home screen';
  String get simpleServerList => isRu ? 'Простой список' : 'Simple list';
  String get simpleServerListHint =>
      isRu ? 'Только имя сервера и пинг' : 'Server name and ping only';
  String get gridServerList => isRu ? 'Сетка карточек' : 'Card grid';
  String get gridServerListHint => isRu
      ? 'Три колонки: флаг, имя, протокол и пинг'
      : 'Three columns: flag, name, protocol, and ping';
  String get gridServerListOn => isRu ? 'Список' : 'List';
  String get gridServerListOff => isRu ? 'Сетка' : 'Grid';

  String get appearance => isRu ? 'Внешний вид' : 'Appearance';
  String get themeMode => isRu ? 'Тема' : 'Theme';
  String get themeSystem => isRu ? 'Система' : 'System';
  String get themeLight => isRu ? 'Светлая' : 'Light';
  String get themeDark => isRu ? 'Тёмная' : 'Dark';
  String get colorScheme => isRu ? 'Цветовая схема' : 'Color scheme';
  String get paletteForest => isRu ? 'Лес' : 'Forest';
  String get paletteSystem => isRu ? 'Как в Android' : 'Match Android';
  String get paletteSystemDesktop => isRu ? 'Как в системе' : 'Match system';
  String get paletteOcean => isRu ? 'Океан' : 'Ocean';
  String get paletteIndigo => isRu ? 'Индиго' : 'Indigo';
  String get paletteEmber => isRu ? 'Янтарь' : 'Ember';
  String get paletteSlate => isRu ? 'Сланец' : 'Slate';
  String get paletteSand => isRu ? 'Песок' : 'Sand';
  String get navigation => isRu ? 'Навигация' : 'Navigation';
  String get actions => isRu ? 'Действия' : 'Actions';
  String get commandPalette => isRu ? 'Команды' : 'Commands';
  String get commandPaletteHint =>
      isRu ? 'Команда или раздел…' : 'Type a command or section…';
  String get commandPaletteEmpty => isRu ? 'Ничего не найдено' : 'No matches';
  String get commandPaletteOpen => isRu ? 'Палитра команд' : 'Command palette';
  String get cardOutlines => isRu ? 'Обводка карточек' : 'Card outlines';
  String get cardOutlinesHint =>
      isRu ? 'Рамка только вокруг карточек' : 'Borders around cards only';
  String get hideAddresses => isRu ? 'Размывать адреса' : 'Blur addresses';
  String get hideAddressesHint => isRu
      ? 'Размывает IP, домены и порты в списках'
      : 'Blurs IPs, domains and ports in lists';
  String get copyAddress => isRu ? 'Скопировать адрес' : 'Copy address';
  String get showAddresses => isRu ? 'Показать адреса' : 'Show addresses';
  String get smoothScrolling => isRu ? 'Плавная прокрутка' : 'Smooth scrolling';
  String get smoothScrollingHint => isRu
      ? 'Плавное движение при прокрутке колёсиком'
      : 'Smooth mouse-wheel scrolling';
  String get desktopUiScale => isRu ? 'Размер интерфейса' : 'Interface size';
  String get desktopUiScaleHint => isRu
      ? 'Текст и иконки в окне Thujia'
      : 'Text and icons in the Thujia window';

  String get appLock => isRu ? 'Блокировка приложения' : 'App lock';
  String get appLockHint => isRu
      ? 'Отпечаток или PIN. VPN не отключается'
      : 'Fingerprint or PIN. VPN stays on';
  String get appLockUnlock => isRu ? 'Разблокировать' : 'Unlock';
  String get appLockUnavailable => isRu
      ? 'На этом устройстве нет доступной блокировки экрана'
      : 'Screen lock is not available on this device';
  String get windowsSection => 'Windows';
  String get closeToTray => isRu ? 'Закрывать в трей' : 'Close to tray';
  String get closeToTrayHint => isRu
      ? 'Крестик прячет окно, VPN остаётся'
      : 'The close button hides the window. VPN stays up';
  String get windowsAutostart =>
      isRu ? 'Запускать с Windows' : 'Start with Windows';
  String get windowsAutostartHint => isRu
      ? 'Запускает Thujia в трее после входа в систему'
      : 'Starts Thujia in the tray after sign-in';
  String get desktopNeedsAdmin => isRu
      ? 'Запустите Thujia от имени администратора'
      : 'Run Thujia as Administrator';
  String get desktopElevating =>
      isRu ? 'Запрос прав администратора…' : 'Requesting Administrator rights…';
  String get desktopSidecarMissing => isRu
      ? 'Не найден компонент для этого протокола. Переустановите Thujia.'
      : 'A component required by this protocol is missing. Reinstall Thujia.';
  String get desktopSocksPortBusy => isRu
      ? 'Локальный порт прокси уже занят. Закройте другую VPN-программу и повторите подключение.'
      : 'The local proxy port is already in use. Close the other VPN app and try again.';
  String get windowsHotkeys =>
      isRu ? 'Глобальные сочетания клавиш' : 'Global shortcuts';
  String get windowsHotkeysHint => isRu
      ? 'Ctrl+Shift+T — подключить или отключить'
      : 'Ctrl+Shift+T toggles the VPN';
  String get windowsHotkeyBusy => isRu
      ? 'Ctrl+Shift+T уже занят другой программой'
      : 'Ctrl+Shift+T is already used by another app';
  String get windowsSettingFailed => isRu
      ? 'Не удалось изменить настройку Windows'
      : 'Could not change the Windows setting';
  String get windowsProtocols =>
      isRu ? 'Открывать VPN-ссылки' : 'Open VPN links';
  String get windowsProtocolsHint => isRu
      ? 'vless://, ss:// и остальные откроются в Thujia'
      : 'vless://, ss:// and the rest open in Thujia';
  String get windowsTrayShow => isRu ? 'Показать' : 'Show';
  String get windowsTrayExit => isRu ? 'Выход' : 'Exit';
  String get windowsTrayConnected =>
      isRu ? 'Thujia — подключено' : 'Thujia — connected';
  String get windowsTrayDisconnected =>
      isRu ? 'Thujia — не подключено' : 'Thujia — disconnected';
  String get windowsTrayConnecting =>
      isRu ? 'Thujia — подключение…' : 'Thujia — connecting…';
  String get windowsTrayError => isRu ? 'Thujia — ошибка' : 'Thujia — error';
  String get batteryUnrestricted =>
      isRu ? 'Не отключать VPN' : 'Keep VPN alive';
  String get batteryUnrestrictedHint => isRu
      ? 'Убрать оптимизацию батареи для Thujia'
      : 'Turn off battery optimization for Thujia';
  String get batteryUnrestrictedOn => isRu ? 'Ограничений нет' : 'Unrestricted';
  String get batteryUnrestrictedOff =>
      isRu ? 'Система может остановить VPN' : 'The system may stop the VPN';

  String get swipeSubscriptions =>
      isRu ? 'Свайп между подписками' : 'Swipe between subscriptions';
  String get swipeSubscriptionsHint => isRu
      ? 'Листайте подписки влево или вправо'
      : 'Swipe left or right to switch subscriptions';
  String switchedToSubscription(String name) =>
      isRu ? 'Подписка: $name' : 'Subscription: $name';

  String get connectStepsShow => isRu ? 'Шаги подключения' : 'Connection steps';
  String get connectStepsShowHint =>
      isRu ? 'Показывать ход подключения' : 'Show connection progress';
  String get connectStepsHide => isRu ? 'Скрыть шаги' : 'Hide steps';
  String get connectStepsExpand => isRu ? 'Показать шаги' : 'Show steps';
  String get connectStepReady => isRu ? 'Сеть' : 'Network';
  String get connectStepLink => isRu ? 'Связь' : 'Connection';
  String connectHeadlineStart(String core) =>
      isRu ? '$core: запуск…' : '$core: starting…';
  String connectHeadlineWait(String core, String step) =>
      isRu ? '$core: $step…' : '$core: $step…';
  String get connectHeadlineReady => isRu ? 'Сеть: готово' : 'Network: ready';
  String connectHeadlineFailed(String step) =>
      isRu ? 'Обрыв на шаге $step' : 'Stopped at $step';

  String get connectLogTagNet => isRu ? 'Сеть' : 'Net';
  String get connectLogTagNode => isRu ? 'Сервер' : 'Server';
  String connectLogMode(String proto, String transport) => isRu
      ? 'Подключение: $proto · $transport'
      : 'Connection: $proto · $transport';
  String connectLogNode(String host) =>
      isRu ? 'Подключаемся к $host' : 'Connecting to $host';
  String connectLogOlcrtcRoom(String room) =>
      isRu ? 'Комната: $room' : 'Room: $room';
  String connectLogStarting(String core) =>
      isRu ? 'Запускаем $core…' : 'Starting $core…';
  String connectLogStarted(String core) =>
      isRu ? '$core запущен' : '$core started';
  String get connectLogOlcrtcWait => isRu
      ? 'Ждём второй клиент olcRTC в этой комнате.'
      : 'Waiting for another olcRTC client in this room.';
  String get connectLogXrayWait =>
      isRu ? 'Запускаем сетевой туннель…' : 'Starting the network tunnel…';
  String get connectLogAwgWait => isRu
      ? 'Ждём ответа сервера AmneziaWG…'
      : 'Waiting for the AmneziaWG server…';
  String get connectLogTtWait => isRu
      ? 'TrustTunnel устанавливает защищённое соединение…'
      : 'TrustTunnel is establishing a secure connection…';
  String get connectLogMieruWait =>
      isRu ? 'Запускаем mieru…' : 'Starting mieru…';
  String get connectLogQwdttWait =>
      isRu ? 'Запускаем qWDTT…' : 'Starting qWDTT…';
  String get connectLogCsqttWait =>
      isRu ? 'Запускаем CSQTT…' : 'Starting CSQTT…';
  String get connectLogOpenfluxWait =>
      isRu ? 'Запускаем OpenFlux…' : 'Starting OpenFlux…';
  String get connectLogMihomoWait =>
      isRu ? 'Запускаем mihomo…' : 'Starting mihomo…';
  String connectLogSingboxWait(String proto) => isRu
      ? 'Подключаем $proto через sing-box…'
      : 'Connecting $proto through sing-box…';
  String connectLogUp(String core) =>
      isRu ? 'Туннель поднят ($core)' : 'Tunnel is up ($core)';
  String get connectLogFailed => friendlyError;

  String get countryLabelMode => isRu ? 'Подпись страны' : 'Country label';
  String get countryLabelFlag => isRu ? 'Только флаг' : 'Flag only';
  String get countryLabelCode => isRu ? 'Флаг + код' : 'Flag + code';
  String get countryLabelName => isRu ? 'Флаг + название' : 'Flag + name';

  String get applyFilters => isRu ? 'Готово' : 'Done';
  String get clearFilters => isRu ? 'Сбросить' : 'Clear';

  String get createLocalSubscription =>
      isRu ? 'Создать свою подписку' : 'Create my subscription';
  String get createLocalHint =>
      isRu ? 'Свой список серверов' : 'Your own server list';
  String get importLink => isRu ? 'Вставить ссылку' : 'Paste a link';
  String get importLinkHint =>
      isRu ? 'Одна ссылка или несколько сразу' : 'One link or several at once';
  String get importQr => isRu ? 'Сканировать QR' : 'Scan QR';
  String get editLocal => isRu ? 'Редактировать' : 'Edit';
  String get shareSubscription => isRu ? 'Поделиться' : 'Share';
  String get shareSubscriptionHint => isRu
      ? 'QR-код или ссылка для другого устройства'
      : 'QR code or link for another device';
  String get copyLink => isRu ? 'Скопировать ссылку' : 'Copy link';
  String get shareQrTooLong => isRu
      ? 'Ссылка слишком длинная для QR-кода. Скопируйте её.'
      : 'The link is too long for a QR code. Copy it instead.';
  String get addServerLink => isRu ? 'Добавить сервер' : 'Add server';
  String get removeServer => isRu ? 'Удалить сервер' : 'Remove server';
  String get localBadge => isRu ? 'Своя' : 'Local';
  String get linksImported => isRu ? 'Ссылки добавлены' : 'Links imported';
  String get externalImportTitle =>
      isRu ? 'Добавить из другого приложения?' : 'Add from another app?';
  String get externalImportBody => isRu
      ? 'Другое приложение передало ссылку. Добавляйте только то, чему доверяете.'
      : 'Another app sent this link. Only add links you trust.';
  String get copiedShare => isRu ? 'Ссылки скопированы' : 'Links copied';
  String get noShareLinks =>
      isRu ? 'Нечем поделиться — нет ссылок' : 'Nothing to share yet';
  String get qrPermission =>
      isRu ? 'Нужен доступ к камере' : 'Camera permission required';
  String get unsupportedProtocol => isRu
      ? 'Этот формат ссылки не поддерживается'
      : 'This link format is not supported';
  String get coreNotReady => isRu
      ? 'В ссылке не хватает данных. Обновите подписку.'
      : 'This link is incomplete. Refresh the subscription.';
  String get coreNotReadyAwg => isRu
      ? 'В ссылке AmneziaWG не хватает данных. Обновите подписку.'
      : 'This AmneziaWG link is incomplete. Refresh the subscription.';
  String get mtprotoTelegramOnly => isRu
      ? 'Это прокси для Telegram, не VPN для всего телефона'
      : 'This is a Telegram proxy, not a system VPN';
  String get mtprotoOpenedTelegram =>
      isRu ? 'Открыли в Telegram' : 'Opened in Telegram';
  String get mtprotoTelegramMissing =>
      isRu ? 'Telegram не открылся' : 'Telegram didn’t open';
  String get panelInboundNotClient =>
      isRu ? 'Эта ссылка предназначена для сервера' : 'This is a server link';
  String get coreProtocolMismatch => isRu
      ? 'Выберите режим «Авто» для этого сервера'
      : 'Select Auto mode for this server';
  String get vpnCore => isRu ? 'Режим подключения' : 'Connection mode';
  String get vpnCoreHint => isRu
      ? 'Авто выбирает ядро по протоколу и больше не переключает его само'
      : 'Auto picks a core per protocol and does not switch it on failure';
  String get vpnCoreAuto => isRu ? 'Авто' : 'Auto';
  String get vpnCoreAutoHint => isRu
      ? 'Xray для VLESS/VMess/Trojan/SS, sing-box для HY2/TUIC и остальных'
      : 'Xray for VLESS/VMess/Trojan/SS, sing-box for HY2/TUIC and the rest';
  String get fallbackToXray => isRu
      ? 'Пробуем другой способ подключения…'
      : 'Trying another connection method…';
  String get vpnCoreSingbox => 'sing-box';
  String get vpnCoreXray => 'Xray';
  String get vpnCoreMihomo => 'Mihomo';
  String coreOnCard(String name) => isRu ? 'Режим: $name' : 'Mode: $name';
  String coreOnCardAuto(String name) =>
      isRu ? 'Режим: Авто · $name' : 'Mode: Auto · $name';
  String get proxyNotResponding => isRu
      ? 'Сервер не отвечает. Выберите другой.'
      : 'The server isn’t responding. Try another one.';
  String get settingsSectionConnection => settingsConnection;
  String get settingsSectionDisplay => settingsDisplay;
  String get settingsSectionHelp => isRu ? 'Справка' : 'Help';
  String get settingsTechVpn => isRu ? 'Туннель и DNS' : 'Tunnel & DNS';
  String get settingsDiagnosticsHint =>
      isRu ? 'Журнал для поиска проблем' : 'Logs for troubleshooting';
  String get settingsAboutHint =>
      isRu ? 'Версия и авторы' : 'Version and credits';
  String get aboutTagline => isRu ? 'VPN для телефона' : 'VPN for your phone';
  String get aboutTaglineDesktop =>
      isRu ? 'VPN для компьютера' : 'VPN for your computer';
  String get aboutSectionUpdates => isRu ? 'Обновления' : 'Updates';
  String get updateCheck => isRu ? 'Проверить обновления' : 'Check for updates';
  String get updateChecking => isRu ? 'Проверяем GitHub…' : 'Checking GitHub…';
  String get updateUpToDate =>
      isRu ? 'Установлена последняя версия' : 'You are up to date';
  String get updateCheckFailed =>
      isRu ? 'Не удалось проверить обновления' : 'Could not check for updates';
  String updateAvailable(String version) =>
      isRu ? 'Доступна версия $version' : 'Version $version is available';
  String get updateTapForNotes =>
      isRu ? 'Нажмите, чтобы посмотреть изменения' : 'Tap to read the changes';
  String get updateWhatNew => isRu ? 'Что нового' : 'What’s new';
  String get updateLater => isRu ? 'Позже' : 'Later';
  String get updateInstall =>
      isRu ? 'Скачать и установить' : 'Download and install';
  String updateDownloading(int percent) =>
      isRu ? 'Скачиваем… $percent%' : 'Downloading… $percent%';
  String get updateVerifying =>
      isRu ? 'Проверяем SHA-256…' : 'Verifying SHA-256…';
  String get updateInstalling =>
      isRu ? 'Запускаем установщик…' : 'Starting the installer…';
  String get updateInstallStarted => isRu
      ? 'Установщик открыт. Подтвердите установку.'
      : 'Installer opened. Confirm the installation.';
  String get updatePermissionRequired => isRu
      ? 'Разрешите установку из этого источника и нажмите «Установить» ещё раз.'
      : 'Allow installs from this source, then tap Install again.';
  String get updateOpened =>
      isRu ? 'Файл открыт в системе.' : 'The file was opened.';
  String get updateRestartRequired => isRu
      ? 'Обновление загружено. Перезапустите приложение.'
      : 'Update downloaded. Restart the app.';
  String get updateNoAsset => isRu
      ? 'В этом релизе нет файла для вашей платформы.'
      : 'This release has no file for your platform.';
  String get updateNoNotes =>
      isRu ? 'В релизе нет описания изменений.' : 'No release notes provided.';
  String updateCurrentVersion(String version) =>
      isRu ? 'Сейчас: $version' : 'Current: $version';
  String get updateOpenRelease =>
      isRu ? 'Открыть страницу релиза' : 'Open release page';
  String updateFailed(String message) =>
      isRu ? 'Не удалось обновить: $message' : 'Update failed: $message';
  String get techSectionTun => 'TUN';
  String get techSectionDns => 'DNS';
  String get techSectionAdvanced => isRu ? 'Дополнительно' : 'Advanced';
  String get techMtu => 'MTU';
  String get techMtuHint => isRu
      ? 'При обрывах соединения попробуйте 1280'
      : 'If the connection drops, try 1280';
  String get techStack => isRu ? 'Режим сети' : 'Network mode';
  String get techStackHint => isRu
      ? 'Только для sing-box TUN. На пути Xray не применяется.'
      : 'Only for the sing-box TUN. Not used on the Xray path.';
  String get techStackGvisor => isRu ? 'Совместимый' : 'Compatible';
  String get techStackSystem => isRu ? 'Системный' : 'System';
  String get techStackMixed => isRu ? 'Смешанный' : 'Mixed';
  String get techStrictRoute =>
      isRu ? 'Фиксировать маршруты VPN' : 'Lock VPN routes';
  String get techStrictRouteHint => isRu
      ? 'Только для sing-box TUN. Снижает риск обхода VPN. Это не аварийная блокировка интернета.'
      : 'Only for the sing-box TUN. Reduces VPN bypass. This is not an internet kill switch.';
  String get techIpv6 => 'IPv6';
  String get techIpv6Hint => isRu
      ? 'Помогает закрыть обход VPN через IPv6'
      : 'Helps block IPv6 bypass of the VPN';
  String get techUseFragment => isRu ? 'Фрагментация' : 'Fragmentation';
  String get techUseFragmentHint => isRu
      ? 'Xray: дробит TLS ClientHello. Может помочь при DPI.'
      : 'Xray: splits the TLS ClientHello. May help against DPI.';
  String get techUseMux => 'Mux';
  String get techUseMuxHint => isRu
      ? 'Может ускорить или замедлить сайты'
      : 'May speed sites up or slow them down';
  String get techAllowLan => isRu ? 'Разрешить LAN' : 'Allow LAN';
  String get techAllowLanHint => isRu
      ? 'Принтеры, ТВ и другие устройства в домашней сети ходят напрямую, не через VPN'
      : 'Printers, TVs and other devices on your LAN stay direct, not through the VPN';
  String get techDnsRemote => isRu ? 'Основной DNS' : 'Primary DNS';
  String get techDnsLocal => isRu ? 'Резервный DNS' : 'Fallback DNS';
  String get techDnsRemoteProtocol => isRu ? 'Протокол DNS' : 'DNS protocol';
  String get techDnsRemoteProtocolHint => isRu
      ? 'UDP, DNS over TLS или DNS over HTTPS'
      : 'UDP, DNS over TLS, or DNS over HTTPS';
  String get techDnsProtoUdp => 'UDP';
  String get techDnsProtoTls => 'DoT (TLS)';
  String get techDnsProtoHttps => 'DoH (HTTPS)';
  String get techDnsStrategy => 'IPv4 / IPv6';
  String get techDnsStrategyHint => isRu
      ? 'Что предпочитать, если есть оба адреса'
      : 'Which address to prefer when both exist';
  String get techDnsIpv4Only => 'IPv4';
  String get techDnsPreferIpv4 => isRu ? 'Сначала IPv4' : 'Prefer IPv4';
  String get techDnsPreferIpv6 => isRu ? 'Сначала IPv6' : 'Prefer IPv6';
  String get techDnsIpv6Only => 'IPv6';
  String get techSniffTimeout =>
      isRu ? 'Таймаут определения' : 'Detect timeout';
  String get techSniffTimeoutHint => isRu
      ? 'Только для sing-box TUN: сколько ждать SNI/домен, чтобы сработали adblock и GeoData.'
      : 'Only for the sing-box TUN: how long to wait for SNI/domain so adblock and GeoData can match.';
  String get techLogLevel => isRu ? 'Подробность журнала' : 'Log detail';
  String get techLogLevelHint => isRu
      ? 'Подробный журнал нужен только для диагностики'
      : 'Detailed logs are only needed for troubleshooting';
  String get techLogWarn => 'warn';
  String get techLogInfo => 'info';
  String get techLogDebug => 'debug';
  String get techLogTrace => 'trace';
  String get techTrafficTrace =>
      isRu ? 'Писать трафик в журнал' : 'Log traffic';
  String get techTrafficTraceHint => isRu
      ? 'Включайте только для диагностики'
      : 'Enable only while troubleshooting';
  String get techResetDefaults =>
      isRu ? 'Сбросить по умолчанию' : 'Reset to defaults';
  String get vpnCoreXrayHint => isRu
      ? 'VLESS, VMess, Trojan, Shadowsocks'
      : 'VLESS, VMess, Trojan, Shadowsocks';
  String get vpnCoreMihomoHint => isRu
      ? 'VLESS, VMess, Trojan, Shadowsocks, HY2, TUIC, WG, AnyTLS'
      : 'VLESS, VMess, Trojan, Shadowsocks, HY2, TUIC, WG, AnyTLS';
  String get clearSelection => isRu ? 'Снять все' : 'Clear all';
  String get confirmDeleteTitle => isRu ? 'Удалить?' : 'Delete?';
  String get confirmDeleteSubscription => isRu
      ? 'Подписка и её серверы будут удалены.'
      : 'The subscription and its servers will be removed.';
  String get confirmDeleteServer => isRu
      ? 'Сервер будет удалён из этой подписки.'
      : 'The server will be removed from this subscription.';
  String get qrScanTitle => isRu ? 'Сканер QR' : 'QR scanner';
  String get qrTorch => isRu ? 'Фонарик' : 'Flashlight';
  String get qrHint =>
      isRu ? 'Наведите камеру на QR-код' : 'Point the camera at a QR code';
  String get navServers => isRu ? 'Серверы' : 'Servers';
  String get navDashboard => isRu ? 'Дашборд' : 'Dashboard';
  String get navLogs => isRu ? 'Лог' : 'Log';
  String get dashStatus => isRu ? 'Статус' : 'Status';
  String get dashNode => isRu ? 'Узел' : 'Node';
  String get dashUptime => isRu ? 'Сессия' : 'Session';
  String get dashTraffic => isRu ? 'Трафик' : 'Traffic';
  String get dashPingChart => isRu ? 'Серверы' : 'Servers';
  String get dashHistory => isRu ? 'Прошлые сессии' : 'Past sessions';
  String get dashHistoryEmpty => isRu
      ? 'Запись появится, когда отключите VPN'
      : 'A row appears after you disconnect';
  String get dashTrafficEmpty => isRu
      ? 'График появится, когда пойдёт трафик'
      : 'The chart appears once traffic starts';
  String get dashClearHistory => isRu ? 'Очистить' : 'Clear';
  String get dashDownload => isRu ? 'Загрузка' : 'Download';
  String get dashUpload => isRu ? 'Отдача' : 'Upload';
  String get dashNodePing => isRu ? 'Пинг узла' : 'Node ping';
  String get dashBestServers => isRu ? 'Быстрее сейчас' : 'Fastest now';
  String get dashSlowTunnel => isRu
      ? 'Туннель тормозит — цифры через него высокие'
      : 'The tunnel is slow, so these numbers are high';
  String dashPingProgress(int done, int total) =>
      isRu ? 'Проверка $done из $total' : 'Checking $done of $total';
  String dashPingAlive(int alive, int total) =>
      isRu ? 'Ответили $alive из $total' : '$alive of $total replied';
  String pingProgressAlive(int alive) => isRu ? 'живых $alive' : 'alive $alive';
  String pingProgressEta(String clock) =>
      isRu ? '~$clock осталось' : '~$clock left';
  String pingProgressPhase(PingProgressPhase phase) => switch (phase) {
    PingProgressPhase.idle ||
    PingProgressPhase.starting => isRu ? 'Старт' : 'Starting',
    PingProgressPhase.xray => 'Xray',
    PingProgressPhase.singbox => 'sing-box',
    PingProgressPhase.mihomo => 'Mihomo',
    PingProgressPhase.socks => isRu ? 'SOCKS' : 'SOCKS',
    PingProgressPhase.wireguard => 'WireGuard',
    PingProgressPhase.awg => 'AmneziaWG',
    PingProgressPhase.host => isRu ? 'Хост' : 'Host',
    PingProgressPhase.tcp => isRu ? 'До сервера' : 'To server',
    PingProgressPhase.finishing => isRu ? 'Завершение' : 'Finishing',
  };
  String get dashPingDirect => isRu ? 'До сервера' : 'To the server';
  String get pingConnectedTcpNote => isRu
      ? 'Пока VPN подключён, фоновый пинг списка идёт TCP до порта. Реальный пинг через туннель — у активного сервера.'
      : 'While the VPN is on, background list pings use TCP to the port. The active server shows the real tunnel ping.';
  String get colType => isRu ? 'Тип' : 'Type';
  String get colRemarks => isRu ? 'Имя' : 'Remarks';
  String get colIndex => '#';
  String get colAddress => isRu ? 'Адрес' : 'Address';
  String get colPort => isRu ? 'Порт' : 'Port';
  String get colTransport => isRu ? 'Транспорт' : 'Transport';
  String get colDelay => isRu ? 'Пинг' : 'Ping';
  String get colDelayTcp => isRu ? 'TCP' : 'TCP';
  String get colDelayTcpHint => isRu
      ? 'TCP до порта — не проверка VPN'
      : 'TCP to the port — not a VPN check';
  String get colSpeed => isRu ? 'Скорость' : 'Speed';
  String get colResize =>
      isRu ? 'Потяните, чтобы изменить ширину' : 'Drag to resize';
  String get colResizeReset =>
      isRu ? 'Двойной клик — сбросить ширины' : 'Double-click to reset widths';
  String get searchServers => isRu ? 'Найти сервер' : 'Find a server';
  String get logAutoRefresh => isRu ? 'Автообновление' : 'Auto refresh';
  String get logWrap => isRu ? 'Перенос строк' : 'Wrap lines';
  String get logResize =>
      isRu ? 'Потяните, чтобы изменить высоту' : 'Drag to resize';
  String get desktopEngineMissing => isRu
      ? 'Не найдены компоненты VPN. Переустановите Thujia.'
      : 'VPN components are missing. Reinstall Thujia.';
  String get vpnCoreHintDesktop => isRu
      ? 'Авто: Xray, AWG, TrustTunnel, olcRTC, Mieru, qWDTT, CSQTT, sing-box. Mihomo — вручную.'
      : 'Auto: Xray, AWG, TrustTunnel, olcRTC, Mieru, qWDTT, CSQTT, sing-box. Mihomo is manual.';
  String get saveTooltip => isRu ? 'Сохранить выбор' : 'Save selection';
  String get windowMinimize => isRu ? 'Свернуть' : 'Minimize';
  String get windowRestore => isRu ? 'Восстановить' : 'Restore';
  String get windowMaximize => isRu ? 'Развернуть' : 'Maximize';
  String get windowClose => isRu ? 'Закрыть' : 'Close';

  String nodesHeader(int n) => isRu ? 'Серверы ($n)' : 'Servers ($n)';
  String serversCount(int n) => isRu ? '$n серверов' : '$n servers';
  String ms(int value) => isRu ? '$value мс' : '$value ms';
  String appsSelected(int n) => isRu ? 'Выбрано: $n' : 'Selected: $n';
  String connectedWithPing(int ms) =>
      isRu ? 'Подключено · $ms мс' : 'Connected · $ms ms';

  String get engineStartFailed => isRu
      ? 'Ядро не запустилось. Другой сервер или режим «Авто».'
      : 'The engine failed to start. Try another server or Auto mode.';
  String get incompleteCredentials => isRu
      ? 'В ссылке не хватает ключа или пароля. Обновите подписку.'
      : 'This link is missing a key or password. Refresh the subscription.';
  String get awgNeedsSidecar => isRu
      ? 'Нужен amneziawg-go.exe рядом с Thujia — без него AWG не запускается.'
      : 'amneziawg-go.exe must sit next to Thujia — AWG will not start without it.';
  String get qwdttConnectFailed => isRu
      ? 'qWDTT не поднялся (нужны живые VK/TURN). Возьмите другой узел.'
      : 'qWDTT did not come up (needs live VK/TURN). Try another node.';
  String get csqttConnectFailed => isRu
      ? 'CSQTT не поднялся (нужны живые VK/TURN). Возьмите другой узел.'
      : 'CSQTT did not come up (needs live VK/TURN). Try another node.';
  String get openfluxConnectFailed => isRu
      ? 'OpenFlux не поднялся. Обновите подписку или другой узел.'
      : 'OpenFlux failed to start. Refresh the subscription or try another node.';
  String get mieruConnectFailed => isRu
      ? 'Mieru не запустился. Обновите подписку или другой узел.'
      : 'Mieru failed to start. Refresh the subscription or try another node.';
  String get olcrtcConnectFailed => isRu
      ? 'olcRTC не дошёл до комнаты. Проверьте ссылку.'
      : 'olcRTC did not reach the room. Check the link.';
  String get errorShowMore => isRu ? 'Подробнее' : 'More';
  String get errorShowLess => isRu ? 'Свернуть' : 'Less';

  String get favorite => isRu ? 'В избранное' : 'Favorite';
  String get unfavorite => isRu ? 'Убрать из избранного' : 'Remove favorite';
  String get copyNodeLink => isRu ? 'Копировать ссылку' : 'Copy node link';
  String get pingThisNode => isRu ? 'Пинг этого сервера' : 'Ping this server';
  String get shareNodeQr => isRu ? 'QR сервера' : 'Server QR';
  String get nodeCopied => isRu ? 'Ссылка скопирована' : 'Link copied';
  String get noNodeLink => isRu
      ? 'У этого сервера нет ссылки для копирования'
      : 'This server has no share link';

  String get exitIp => isRu ? 'IP выхода' : 'Exit IP';
  String get exitIpChecking => isRu ? 'Проверяем IP…' : 'Checking IP…';
  String get tunnelVerified => isRu ? 'Туннель отвечает' : 'Tunnel responds';
  String get dashPingEmptyHint => isRu
      ? 'Сейчас нет измерений. Нажмите «Пинг» или подождите автопроверку.'
      : 'No measurements yet. Tap Ping or wait for the automatic check.';

  String get subExpire => isRu ? 'Срок' : 'Until';
  String get subQuota => isRu ? 'Трафик' : 'Traffic';
  String get subExpired => isRu ? 'Подписка истекла' : 'Subscription expired';
  String subDaysLeft(int n) => isRu ? 'ещё $n дн.' : '$n days left';

  String get subAutoRefresh =>
      isRu ? 'Обновлять подписки' : 'Refresh subscriptions';
  String get subAutoRefreshOff => isRu ? 'Вручную' : 'Manual';
  String get subAutoRefresh1h => isRu ? 'Каждый час' : 'Every hour';
  String get subAutoRefresh6h => isRu ? 'Каждые 6 часов' : 'Every 6 hours';
  String get subAutoRefresh12h => isRu ? 'Каждые 12 часов' : 'Every 12 hours';
  String get subAutoRefresh24h => isRu ? 'Раз в сутки' : 'Once a day';

  String get backup => isRu ? 'Резервная копия' : 'Backup';
  String get backupExport => isRu ? 'Сохранить копию' : 'Save backup';
  String get backupImport => isRu ? 'Восстановить' : 'Restore';
  String get backupPlaintextTitle =>
      isRu ? 'Файл без шифрования' : 'Unencrypted file';
  String get backupPlaintextBody => isRu
      ? 'Резервная копия содержит URL подписок, UUID и пароли узлов в открытом виде. Передавайте её только туда, где эти данные будут в безопасности.'
      : 'The backup contains subscription URLs, UUIDs and node passwords in plain text. Share it only where that data will stay safe.';
  String get backupExported => isRu ? 'Копия сохранена' : 'Backup saved';
  String get backupImported => isRu ? 'Копия восстановлена' : 'Backup restored';
  String get backupInvalid =>
      isRu ? 'Это не копия Thujia' : 'This is not a Thujia backup';

  String get settingsSimple => isRu ? 'Простой режим' : 'Simple mode';
  String get settingsSimpleHint => isRu
      ? 'Спрятать TUN, фрагментацию и прочие тонкости'
      : 'Hide TUN, fragmentation, and other fine-tuning';
  String get settingsAdvanced => isRu ? 'Продвинутые' : 'Advanced';
}
