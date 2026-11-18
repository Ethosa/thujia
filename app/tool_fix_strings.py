# -*- coding: utf-8 -*-
from pathlib import Path

p = Path('lib/l10n/app_strings.dart')
t = p.read_text(encoding='utf-8')
start = t.find('  String get createLocalSubscription')
end = t.find('  String nodesHeader')
if start < 0 or end < 0:
    raise SystemExit(f'markers missing {start} {end}')

block = r'''  String get createLocalSubscription =>
      isRu ? 'Создать свою подписку' : 'Create my subscription';
  String get createLocalHint => isRu
      ? 'Свой список ссылок — можно шерить друзьям'
      : 'Your own link list — share with friends';
  String get importLink => isRu ? 'Импорт ссылки' : 'Import link';
  String get importLinkHint => isRu
      ? 'vless://, naive://, olcrtc:// или несколько строк'
      : 'vless://, naive://, olcrtc:// or multiple lines';
  String get importQr => isRu ? 'Сканировать QR' : 'Scan QR';
  String get editLocal => isRu ? 'Редактировать' : 'Edit';
  String get shareSubscription => isRu ? 'Поделиться' : 'Share';
  String get addServerLink => isRu ? 'Добавить сервер' : 'Add server';
  String get removeServer => isRu ? 'Удалить сервер' : 'Remove server';
  String get localBadge => isRu ? 'Своя' : 'Local';
  String get linksImported => isRu ? 'Ссылки добавлены' : 'Links imported';
  String get copiedShare => isRu ? 'Ссылки скопированы' : 'Links copied';
  String get noShareLinks => isRu
      ? 'Нет ссылок для шеринга (нужен raw URI)'
      : 'No shareable links (raw URI required)';
  String get qrPermission => isRu
      ? 'Нужен доступ к камере'
      : 'Camera permission required';
  String get unsupportedProtocol => isRu
      ? 'Протокол пока не поддерживается для подключения'
      : 'Protocol not supported for connect yet';

'''
p.write_text(t[:start] + block + t[end:], encoding='utf-8')
print('ok', start, end)
