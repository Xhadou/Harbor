// What Windows says where a Mac says something else, and the words of its own sidebar.
const windows: Record<string, string> = {
  'This file is in OneDrive. If "Files On-Demand" is on, the file is a cloud placeholder until it\'s downloaded. Right-click it in File Explorer and pick':
    "Этот файл находится в OneDrive. Если включена функция «Файлы по запросу», до скачивания он остаётся облачным заполнителем. Щёлкните его правой кнопкой мыши в Проводнике и выберите",
  "The icon in the taskbar updates right away.": "Значок на панели задач обновляется сразу.",
  "Re-apply to the taskbar now": "Применить к панели задач сейчас",
  "Fills the screen, but the taskbar stays.": "Заполняет экран, сохраняя панель задач.",
  "Covers everything. The taskbar is hidden.": "Закрывает всё. Панель задач скрыта.",
  "Nothing on this PC is syncing. Sign in again and it carries on.":
    "На этом компьютере ничего не синхронизируется. Войдите снова, и синхронизация продолжится.",
  "Harbor now needs an account. Your profiles and settings on this PC move into it.":
    "Теперь для Harbor нужен аккаунт. Ваши профили и настройки на этом компьютере перейдут в него.",
  "This deletes {username}, its public page, its friends and everything synced to it. It can't be undone. Its profiles are removed from this PC, and your other devices are signed out. Videos you downloaded stay in their folder. Stremio and your other services keep what they have.":
    "Будут удалены аккаунт {username}, его публичная страница, друзья и всё, что с ним синхронизировано. Это действие нельзя отменить. Его профили будут удалены с этого компьютера, а на других устройствах будет выполнен выход. Скачанные видео останутся в своей папке. Данные в Stremio и других сервисах сохранятся.",
  "The terms the Windows app is distributed under, as it includes mpv, FFmpeg and other GPL software.":
    "Условия, на которых распространяется приложение для Windows, так как в него входят mpv, FFmpeg и другое ПО под GPL.",
  "Move focus with the arrow keys and Enter.": "Перемещайте фокус клавишами со стрелками и Enter.",
  "Show sidebar": "Показать боковую панель",
  "Hide sidebar": "Скрыть боковую панель",
  "Show or hide the sidebar": "Показать или скрыть боковую панель",
  "This one can't be changed.": "Это сочетание изменить нельзя.",
  "Harbor links": "Ссылки Harbor",
  "Open harbor:// links in this app": "Открывать ссылки harbor:// в этом приложении",
  "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.":
    "Эти ссылки используются в приглашениях и для общих названий и списков. Если выключить, их снова будет открывать приложение, которое открывало их раньше.",
};

export default windows;
