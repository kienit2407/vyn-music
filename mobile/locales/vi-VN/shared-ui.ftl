# Vietnamese fallback for shared UI used on mobile. Desktop locale files are unchanged.

# Activity, browse and common controls
status-playlist-exported = Đã xuất “{ $title }”
status-export-repeated-page = YouTube Music gửi cùng một trang của danh sách phát hai lần nên chưa thể xuất. Hãy thử lại sau.
home-section-options = Tùy chọn cho { $title }
home-hide-section = Ẩn mục này
backend-cookie-no-sapisid = Cookie không có SAPISID nên không thuộc phiên đã đăng nhập; hãy đăng nhập lại.
ui-play-all = Phát tất cả
ui-resume = Tiếp tục
ui-resume-from = Tiếp tục từ { $title }
ui-duration-seconds = { $seconds } giây
ui-duration-minutes = { $minutes } phút
ui-duration-minutes-seconds = { $minutes } phút, { $seconds } giây
ui-duration-hours = { $hours } giờ
ui-duration-hours-minutes = { $hours } giờ, { $minutes } phút
ui-duration-days = { $days ->
    [one] 1 ngày
   *[other] { $days } ngày
    }
ui-duration-days-hours = { $days ->
    [one] 1 ngày
   *[other] { $days } ngày
    }, { $hours } giờ
ui-hide-song = Ẩn bài hát
ui-unhide-song = Hiện lại bài hát
ui-export-playlist = Xuất
ui-preview-album-cover = Xem trước ảnh bìa album
link-artist-not-found = Không tìm thấy trang nghệ sĩ của { $artist }
nav-new-albums-singles = Album và đĩa đơn mới
nav-showing-results-for = Hiển thị kết quả cho { $query }
nav-did-you-mean = Có phải bạn muốn tìm { $query }?
widget-hide-from-sidebar = Ẩn khỏi thanh bên
widget-show-in-sidebar = Hiện trên thanh bên
widget-pin-speed-dial = Ghim vào Nghe lại
widget-unpin-speed-dial = Bỏ ghim khỏi Nghe lại

# Lyrics and file dialogs
dialog-lyrics-title = Tìm lời bài hát
dialog-lyrics-field-title = Tên bài hát
dialog-lyrics-hint-title = Nhập tên bài hát
dialog-lyrics-field-artist = Nghệ sĩ
dialog-lyrics-hint-artist = Nhập tên nghệ sĩ
dialog-lyrics-field-album = Album
dialog-lyrics-hint-album = Không bắt buộc
dialog-lyrics-field-duration = Thời lượng
dialog-lyrics-hint-duration = Ví dụ: 3:45
dialog-lyrics-search = Tìm kiếm
dialog-lyrics-import = Nhập tệp…
dialog-lyrics-searching = Đang tìm…
dialog-lyrics-no-results = Không tìm thấy lời bài hát. Thử đổi tên bài hát, nghệ sĩ hoặc nhập tệp.
dialog-lyrics-import-empty = Tệp này không chứa lời bài hát có thể sử dụng.
dialog-lyrics-import-failed = Không đọc được tệp: { $error }
dialog-lyrics-import-too-large = Tệp lời bài hát quá lớn (hơn { $limit } MB).
dialog-lyrics-import-not-utf8 = Tệp không có mã hóa văn bản UTF-8 hoặc UTF-16 nên không thể đọc lời bài hát.
dialog-lyrics-search-failed = Không kết nối được với dịch vụ lời bài hát. Kiểm tra kết nối rồi thử lại.
dialog-lyrics-file-filter = Lời bài hát
lyrics-source-local-file = Tệp trên thiết bị
dialog-lyrics-lines = { $count ->
    [one] 1 dòng
   *[other] { $count } dòng
    }
dialog-export-playlist = Xuất danh sách phát
dialog-export-csv = Lưu dưới dạng CSV…
dialog-export-json = Lưu dưới dạng JSON…
dialog-export-extension = Dùng phần mở rộng .{ $extension } cho định dạng này.
player-search-lyrics = Tìm lời bài hát…
player-reset-lyrics = Khôi phục lời tự động
toast-lyrics-saved = Đã lưu lời bài hát
toast-lyrics-reset-failed = Không khôi phục được lời bài hát

# Account, playback and appearance
settings-sign-in-with-cookies = Đăng nhập bằng cookie
settings-sign-in-with-cookies-desc = Dán tiêu đề Cookie từ youtube.com hoặc music.youtube.com trong trình duyệt.
settings-paste-cookies = Dán cookie
settings-open-in-browser = Mở trong trình duyệt
settings-cookie-instructions = Đăng nhập vào youtube.com hoặc music.youtube.com trong cửa sổ duyệt web riêng tư, mở công cụ nhà phát triển (F12 hoặc ⌥⌘I trên Mac). Trong mục Network, tải lại trang, chọn một yêu cầu và sao chép tiêu đề Cookie. Sau đó đóng cửa sổ riêng tư mà không đăng xuất, để trình duyệt ngừng sử dụng phiên đăng nhập đó.
settings-cookie-hint = Tiêu đề Cookie (SAPISID=…; SID=…)
settings-sign-in = Đăng nhập
settings-shuffle-unplayed-albums = Chỉ phát ngẫu nhiên các bài album chưa phát
settings-shuffle-unplayed-albums-desc = Khi bật phát ngẫu nhiên trong một album, chỉ các bài chưa bắt đầu phát trong hàng đợi này được xáo trộn.
settings-crossfade-style = Kiểu chuyển tiếp bài hát
settings-crossfade-style-desc = Chuyển âm đều, tăng giảm âm mượt mà hoặc chuyển phần âm trầm ở khoảng giữa.
settings-crossfade-linear = Tuyến tính
settings-crossfade-smooth = Mượt mà
settings-crossfade-bass-swap = Chuyển âm trầm
settings-volume-step = Bước điều chỉnh âm lượng
settings-volume-step-desc = Mức thay đổi âm lượng mỗi nấc cuộn chuột hoặc khi bấm tăng/giảm âm lượng.
settings-home-music-videos = Hiện video nhạc trên Trang chủ
settings-home-music-videos-desc = Hiện các mục video nhạc và video trong Trang chủ thay vì ẩn chúng.
settings-lyrics-font = Phông chữ lời bài hát
settings-lyrics-font-desc = Chỉ áp dụng cho lời bài hát. Phiên âm và bản dịch vẫn dùng phông chữ của ứng dụng.
settings-lyrics-font-app = Phông chữ của ứng dụng
settings-rubber-band-scrolling = Cuộn đàn hồi
settings-rubber-band-scrolling-desc = Trang có thể cuộn vượt đầu hoặc cuối một đoạn rồi bật trở lại. Khi tắt, trang dừng ngay ở hai đầu.
settings-sharing = Chia sẻ
settings-youtube-links = Sao chép dưới dạng liên kết YouTube
settings-youtube-links-desc = Liên kết được sao chép hoặc chia sẻ sẽ mở youtube.com thay vì music.youtube.com.
settings-hidden-home = Đã ẩn trên Trang chủ
settings-hidden-home-none = Chưa ẩn mục nào. Để ẩn một mục trên Trang chủ, dùng nút ⋮ cạnh tiêu đề.
settings-hidden-home-show = Hiện
settings-media-controls = Điều khiển media
settings-media-controls-desc = Hiển thị bài đang phát trong bảng điều khiển media của hệ thống. Khi tắt, phím điều khiển media không còn gửi lệnh đến ứng dụng.
settings-settings-file = Tệp cài đặt
settings-settings-file-desc = Lưu hoặc nhập lại tùy chọn từ một tệp, chẳng hạn khi chuyển sang thiết bị khác. Tệp không chứa phiên đăng nhập, tài khoản, cửa sổ, thiết bị âm thanh hay thư mục tải xuống của thiết bị này. Ứng dụng sẽ khởi động lại sau khi nhập.
settings-export-settings = Xuất…
settings-import-settings = Nhập…
settings-export-settings-title = Xuất cài đặt
settings-import-settings-title = Nhập cài đặt
settings-keep-downloaded-playlists = Đồng bộ danh sách phát đã tải xuống
settings-keep-downloaded-playlists-desc = Khi tải danh sách phát xuống, tự động bật chế độ duy trì bản tải để các bài được thêm sau cũng được tải xuống. Chỉ áp dụng khi đăng nhập.
settings-kept-cleanup = Xóa bài đã bị gỡ khỏi danh sách phát đã tải
settings-kept-cleanup-desc = Xóa tệp khi bài hát bị gỡ khỏi danh sách phát được duy trì bản tải, hoặc bỏ thích khi bật tải bài đã thích. Giữ các bài bạn tự tải, bài còn ở danh sách phát được duy trì khác và bài đã tải trước khi bật tùy chọn này.
settings-folder-per-artist = Đặt album trong thư mục nghệ sĩ
settings-folder-per-artist-desc = Khi bật tùy chọn phía trên, thư mục album nằm trong thư mục mang tên nghệ sĩ. Album không có một nghệ sĩ chung và các danh sách phát vẫn nằm ở thư mục tải xuống. Album đã tải giữ nguyên vị trí.

# Some shared mini-player and shortcuts settings are still presented on mobile.
settings-auto-mini-player = Chuyển sang trình phát thu nhỏ khi rời ứng dụng
settings-auto-mini-player-desc = Khi chuyển sang ứng dụng khác, cửa sổ thành trình phát thu nhỏ. Quay lại ytm-rs để mở cửa sổ đầy đủ; bấm vào trình phát thu nhỏ để giữ nó.
settings-mini-swipe = Vuốt về góc màn hình
settings-mini-swipe-desc = Vuốt hai ngón trên bàn di chuột qua trình phát thu nhỏ để đưa nó về một góc màn hình thay vì điều chỉnh âm lượng.
settings-mini-pill-opacity = Độ đục của thanh thu nhỏ
settings-mini-pill-opacity-desc = Mức độ đục của nền thanh và thẻ không có ảnh bìa. Chữ, ảnh bìa và các nút vẫn rõ nét.
settings-shortcut-like = Thích bài đang phát hoặc bỏ thích
settings-shortcut-open-settings = Mở Cài đặt
settings-shortcut-toggle-window = Hiện hoặc ẩn cửa sổ
settings-other-keyboard-shortcuts = Các phím tắt khác trong ứng dụng
settings-shortcut-undo = Hoàn tác thao tác mà thông báo cuối cùng cho phép hoàn tác
settings-shortcut-quit = Thoát, kể cả khi bật đóng vào khay hệ thống
extra-shortcut-clear = Xóa
extra-shortcuts-on = Dùng phím tắt toàn hệ thống
extra-shortcuts-focused = Chỉ khi cửa sổ này đang được chọn
extra-shortcuts-focused-desc = Khi ứng dụng khác đang được chọn, ứng dụng đó nhận phím tắt. Phím tắt hiện hoặc ẩn cửa sổ vẫn hoạt động.

# Playlist and settings status
status-added-playlists = { $count ->
    [one] Đã thêm vào danh sách phát
   *[other] Đã thêm vào { $count } danh sách phát
    }
status-removed-playlists = { $count ->
    [one] Đã gỡ khỏi danh sách phát
   *[other] Đã gỡ khỏi { $count } danh sách phát
    }
status-playlists-updated = Đã cập nhật danh sách phát
status-speed-dial-pinned = Đã ghim vào Nghe lại
status-speed-dial-unpinned = Đã bỏ ghim khỏi Nghe lại
status-hidden-from-sidebar = Đã ẩn khỏi thanh bên. Hiện trở lại từ menu tại Thư viện › Danh sách phát.
status-monthly-audience = { $count ->
    [one] { $shown } người nghe mỗi tháng
   *[other] { $shown } người nghe mỗi tháng
    }
status-kept-cleaned-up = { $count ->
    [one] Đã xóa 1 bài bị gỡ khỏi danh sách phát được duy trì bản tải
   *[other] Đã xóa { $count } bài bị gỡ khỏi danh sách phát được duy trì bản tải
    }
status-settings-exported = Đã xuất cài đặt
status-settings-export-failed = Không xuất được cài đặt: { $error }
status-settings-imported = Đã nhập cài đặt. Đang khởi động lại…
status-settings-not-a-settings-file = Đây không phải tệp cài đặt của ứng dụng hoặc tệp bị hỏng. Không có thay đổi nào được áp dụng.
status-settings-from-newer-app = Cài đặt này thuộc phiên bản mới hơn. Hãy cập nhật ứng dụng trước. Không có thay đổi nào được áp dụng.
status-settings-file-empty = Tệp này không chứa cài đặt. Không có thay đổi nào được áp dụng.
status-settings-file-unreadable = Không đọc được tệp. Không có thay đổi nào được áp dụng.
status-settings-bad-value = Giá trị của “{ $setting }” không được ứng dụng hỗ trợ. Không có thay đổi nào được áp dụng.

# Listen together
jam-guest-waiting = Số bài mỗi khách có thể thêm
jam-guest-waiting-desc = Số bài đang chờ mà mỗi khách có thể thêm cùng lúc.
jam-guest-waiting-unlimited = Không giới hạn

# Playlist transfer and sync
transfer-start-batch = Bắt đầu { $count } lượt chuyển
transfer-batch-destination = Mỗi danh sách phát sẽ được chuyển thành một danh sách riêng tư. Bài hát đã thích trên Spotify được chuyển vào Bài hát đã thích trên YouTube Music.
transfer-batch-sequence = Chuyển từng danh sách một và tạm dừng nếu cần kiểm tra bài tương ứng.
transfer-batch-pending = { $count ->
    [one] 1 lượt chuyển đang chờ
   *[other] { $count } lượt chuyển đang chờ
    }
transfer-sp-dc-desc = Dán cookie sp_dc từ open.spotify.com trong trình duyệt.
transfer-paste-sp-dc = Dán cookie sp_dc
transfer-sp-dc-instructions = Mở open.spotify.com trong trình duyệt và mở công cụ nhà phát triển (F12 hoặc ⌥⌘I trên Mac). Trong Application (Storage trên Firefox) › Cookies, sao chép giá trị sp_dc.
transfer-sp-dc-hint = Giá trị cookie sp_dc
transfer-pick-song = Chọn bài hát muốn sử dụng.
transfer-open-playlist-part = Mở phần { $part }
transfer-batch-complete = Đã hoàn tất chuyển hàng loạt
sync-title = Danh sách phát đã đồng bộ
sync-keep = Duy trì đồng bộ
sync-keep-desc = Các bài được thêm vào Spotify sau này cũng được thêm vào đây.
sync-check-now = Kiểm tra ngay
sync-open-playlist = Mở danh sách phát
sync-stop = Dừng đồng bộ
sync-review = Kiểm tra
sync-use-sign-in = Dùng phiên đăng nhập này
sync-other-sign-in = Được tạo bằng phiên đăng nhập YouTube Music khác
sync-checking = Đang kiểm tra Spotify…
sync-up-to-date = Đã cập nhật
sync-never-checked = chưa kiểm tra
sync-checked-now = vừa kiểm tra
sync-checked-minutes = kiểm tra { $count } phút trước
sync-checked-hours = { $count ->
    [one] kiểm tra 1 giờ trước
   *[other] kiểm tra { $count } giờ trước
    }
sync-checked-days = { $count ->
    [one] kiểm tra hôm qua
   *[other] kiểm tra { $count } ngày trước
    }
sync-added = { $count ->
    [one] Đã thêm 1 bài hát
   *[other] Đã thêm { $count } bài hát
    }
sync-to-review = { $count ->
    [one] 1 bài mới cần kiểm tra
   *[other] { $count } bài mới cần kiểm tra
    }
sync-nothing-to-review = Không có bài nào đang chờ kiểm tra
sync-error-other-account = Danh sách phát này đã được đồng bộ bằng phiên đăng nhập YouTube Music khác.
sync-paused-sign-in = Đã tạm dừng · đăng nhập lại vào Spotify
sync-unreadable = Không đọc được: danh sách phát Spotify đã bị xóa hoặc chuyển sang riêng tư
sync-playlist-gone = Danh sách phát YouTube Music đã bị xóa
sync-needs-you = Cần kiểm tra
sync-notice = { $count ->
    [one] Đã thêm 1 bài vào { $name }
   *[other] Đã thêm { $count } bài vào { $name }
    }
sync-auto = Kiểm tra danh sách đã đồng bộ
sync-auto-desc = Tìm bài hát mới trên Spotify khi ứng dụng đang mở.
sync-auto-off = Tắt
sync-auto-start = Khi mở ứng dụng
sync-auto-hours = Mỗi 6 giờ
sync-remove = Gỡ các bài đã bị xóa trên Spotify
sync-removed = { $count ->
    [one] Đã gỡ 1 bài hát
   *[other] Đã gỡ { $count } bài hát
    }
sync-notice-removed = { $count ->
    [one] Đã gỡ 1 bài khỏi { $name }
   *[other] Đã gỡ { $count } bài khỏi { $name }
    }
sync-error-empty = Spotify trả về danh sách phát trống nên không có bài nào bị gỡ.
sync-error-remove = Không gỡ được bài hát khỏi danh sách phát YouTube Music
sync-tag = Đồng bộ từ Spotify
discord-status-both-desc = Hiển thị cả hai dòng dưới tên của bạn theo dạng “Dòng 1 - Dòng 2”. Dòng đầu trên thẻ hồ sơ cũng hiển thị cả hai.
