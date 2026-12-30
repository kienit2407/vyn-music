
# Vyn Mobile 1.1.0 — Chuyển toàn bộ giao diện sang Flutter, giữ Rust Core

**Bản kế hoạch đã cập nhật theo các yêu cầu anh vừa chốt, dùng làm mốc triển khai cuốn chiếu.**

- Bản ổn định hiện tại: Vyn **1.0.3**, Android và iOS, commit `c4d2b3235a829e02ae1ecddc76b78ca999632435` (tag `v1.0.3`). Giữ nguyên cho người dùng trong suốt migration.
- Mục tiêu phát hành: **1.1.0** cho cả Android và iOS (gồm iPadOS); chỉ thay giao diện chính khi hoàn thành từng cổng nghiệm thu và kiểm thử nâng cấp.
- Vyn không chèn quảng cáo; giữ riêng yêu cầu không vượt DRM, quyền truy cập hay cơ chế quảng cáo của nguồn bên thứ ba.
- Phạm vi: 100% chức năng và bug fix **áp dụng được** từ Vyn 1.0.3, Aeri desktop và Aeri Mobile, có danh mục đối chiếu. Giữ Music/Video, MV picture-in-picture (PiP), fullscreen và Karaoke là trải nghiệm riêng. Không port chức năng đặc thù cửa sổ desktop một cách máy móc.
- Tiến hành cuốn chiếu, mỗi giai đoạn có phạm vi, bằng chứng và điều kiện bàn giao. Dừng khi chưa đạt; không gọi một tính năng hoàn thành khi chỉ có UI/mock hoặc biên dịch thành công.
- **Quản trị công việc:** anh đã giao quyền tự chủ triển khai trong phạm vi kế hoạch này. Sau khi gửi bản kế hoạch cuối, chủ động thực hiện cuốn chiếu đến sản phẩm hoàn chỉnh; không hỏi lại từng bước đã được phép. Mỗi phần triển khai xong gửi anh một cập nhật, mỗi đợt kiểm thử xong gửi một cập nhật kết quả/bằng chứng riêng (phân biệt hoàn thành code và QA). Tự xử lý blocker có thể đảo ngược trong phạm vi; nếu phát sinh thay đổi ngoài scope, quyền tài khoản/chữ ký/chi phí, nguy cơ mất dữ liệu hoặc hành động phá hủy thì dừng đúng phần đó và báo anh. Không xóa dữ liệu/cache/file không liên quan, không sửa stable/nhánh đang dùng, không công bố bản chưa qua QA. Bản tài liệu này chỉ sửa kế hoạch; chưa tạo checkout/branch, chưa sửa code, chưa build, chưa phát hành.
- **Quy định UI có gu bắt buộc:** mọi worker thiết kế, triển khai hoặc review bất kỳ giao diện/feature UI nào (không chỉ icon) phải đọc và áp dụng cả hai skill đã cài trên Mac: `frontend-design` và `impeccable`, trước khi ra quyết định thiết kế. Nếu môi trường cloud chưa có, dùng môi trường Mac được cấp quyền để đọc skill thật, không tự giả định hoặc thay thế. Giữ nhận diện Vyn, typography, theme, icon tự vẽ, Liquid Glass trong suốt thật, UX có gu và có chủ đích; không dùng bố cục AI/template đại trà. Mỗi feature cần screenshot/golden và review trực quan ở kích thước/trạng thái phù hợp, chỉnh polish nếu lệch bản sắc hoặc motion/nhịp điệu chưa đạt.
- **Quy định agent bắt buộc trong toàn bộ migration:** mọi worker triển khai, refactor, viết code và review code dùng Astra 6.2 Extra High (`gpt-6.2-astra`, reasoning effort `xhigh`). Root điều phối, kiểm tra diff/bằng chứng và nghiệm thu. Không âm thầm đổi model hoặc hạ mức reasoning; nếu model/mức yêu cầu không khả dụng, dừng và báo anh trước khi thay đổi. Quy định này áp dụng suốt quá trình coding, kể cả sửa bug và review từng giai đoạn.

## 1. Mục tiêu và kiến trúc tổng thể

Xây dựng Vyn Mobile thành ứng dụng nghe nhạc Android và iOS có giao diện Flutter hoàn chỉnh, giữ bản sắc hiện tại của Vyn, cải thiện độ mượt, bổ sung animation và hỗ trợ đầy đủ điện thoại, tablet, màn hình gập.

Giữ lại những giá trị đã phát triển bằng Rust, đồng thời tiếp nhận tính năng mới và bản sửa lỗi phù hợp từ upstream.

| Thành phần | Công nghệ lựa chọn |
|---|---|
| Giao diện | Flutter + Dart |
| Kiến trúc | Clean Architecture, tổ chức theo feature |
| State management | Riverpod |
| Dependency injection | Riverpod |
| Navigation | GoRouter |
| Logic nghiệp vụ | Rust |
| Audio engine, DSP | Rust |
| Kết nối Dart và Rust | flutter_rust_bridge v2 |
| Liquid Glass iOS | UIKit native trên iOS 26+ |
| Glass Android, iOS cũ | Flutter shader |
| Icon giao diện | Vector tự thiết kế 100% |
| Animation | Flutter AnimationController, physics, CustomPainter, shader |
| Lưu trữ hiện có | Rust tiếp tục quản lý |
| Nền tảng | Android, iOS, iPadOS |
| Tổ chức dự án | Cùng repository, hai bản chạy độc lập trong quá trình chuyển đổi |

**Nguyên tắc quan trọng nhất** là chuyển toàn bộ trải nghiệm sang Flutter mà vẫn giữ được chức năng, dữ liệu, khả năng tùy biến và chất lượng âm thanh hiện có của Vyn.

---

## 2. Flutter kết hợp với Rust hoạt động như thế nào?

### 2.1. Mô hình hoạt động

```mermaid
flowchart TD
    UI[Flutter UI]
    RP[Riverpod Controllers]
    UC[Use Cases]
    REPO[Repository Interfaces]
    ADAPTER[Rust Repository Adapters]
    FRB[flutter_rust_bridge]
    CORE[Rust Core]
    AUDIO[Audio Engine và DSP]
    API[Catalog metadata và nguồn media được cấp quyền]
    DATA[Storage và Downloads]
    OS[Android và iOS Services]

    UI --> RP
    RP --> UC
    UC --> REPO
    REPO --> ADAPTER
    ADAPTER --> FRB
    FRB --> CORE
    CORE --> AUDIO
    CORE --> API
    CORE --> DATA
    CORE --> OS
    CORE -->|Events và Snapshots| FRB
    FRB -->|Dart Streams| RP
    RP --> UI
```

`flutter_rust_bridge` là công cụ tự động sinh mã kết nối giữa Dart và Rust. Logic vẫn được viết bằng Rust và biên dịch thành thư viện native chạy trực tiếp trên điện thoại.

Khi build ứng dụng:

1. Cargo biên dịch Rust Core cho kiến trúc CPU và nền tảng tương ứng.
2. `flutter_rust_bridge_codegen` sinh mã kết nối Dart và Rust.
3. Hệ thống build Flutter đóng gói thư viện Rust vào APK, AAB hoặc ứng dụng iOS.
4. Dart gọi các hàm Rust thông qua FFI.
5. Rust trả kết quả bất đồng bộ hoặc phát sự kiện liên tục qua Stream.

Toàn bộ quá trình chạy trên thiết bị, không cần dựng server trung gian.

Tham khảo [FRB Quickstart](https://cjycode.com/flutter_rust_bridge/quickstart) và [FRB Streams](https://cjycode.com/flutter_rust_bridge/guides/types/translatable/stream).

### 2.2. Ví dụ thực tế khi người dùng bấm Play

Đây là API minh họa dự kiến của Rust Core.

```rust
pub async fn play_track(track_id: String) -> Result<()> {
    core().player.play(track_id).await
}

pub async fn pause() -> Result<()> {
    core().player.pause().await
}

pub fn watch_player(
    sink: StreamSink<PlayerSnapshot>,
) -> Result<()> {
    core().player.subscribe(sink)
}
```

Bridge sinh API tương ứng để Dart sử dụng.

```dart
await api.playTrack(trackId: track.id);

await api.pause();

final playback = api.watchPlayer();
```

Trong UI, widget chỉ gọi controller thông qua Riverpod.

```dart
ref.read(playerControllerProvider.notifier).play(track);
```

Khi đó:

- Flutter xử lý hiệu ứng nhấn nút.
- Rust chọn nguồn media được người dùng phép sử dụng, buffer, decode và phát âm thanh.
- Rust thông báo trạng thái loading, playing hoặc error.
- Riverpod cập nhật đúng thành phần đang hiển thị.
- Mini player, màn hình khóa và Now Playing cùng phản ánh một trạng thái.

Âm thanh PCM, dữ liệu decoder và buffer không đi qua Dart theo từng frame.

### 2.3. Công việc phải thực hiện trên Rust hiện tại

Sau khi kiểm tra source, em xác định đây là phần quan trọng nhất của dự án.

Hiện tại một phần logic nghiệp vụ đang nằm trong `ui::App` và vòng lặp egui, bao gồm xử lý response, chuyển bài, queue, khôi phục phiên và lệnh từ hệ điều hành.

Cần tách chúng thành Rust Core độc lập.

| Thành phần | Sau khi chuyển đổi |
|---|---|
| Backend, API, streaming | Giữ Rust |
| Audio, EQ, Reverb, Limiter | Giữ Rust |
| Queue, shuffle, repeat | Tách khỏi UI, giữ Rust |
| Xử lý hết bài, autoplay | Rust chạy độc lập |
| Lyrics parsing, đồng bộ thời gian | Rust |
| Karaoke rendering | Flutter |
| Theme parsing, cấu hình | Rust |
| Theme rendering | Flutter |
| Navigation, popup, gesture | Flutter |
| Video decoding | Rust hoặc adapter native dùng nguồn video được cấp quyền, dưới một phiên playback |
| Video rendering | Flutter Texture / lớp native phù hợp với PiP và fullscreen; không gửi frame qua Stream |
| MediaSession, Control Center | Native kết nối Rust |

Rust Core không phụ thuộc vào `egui::Context`, `eframe::Frame`, vòng lặp vẽ hay việc Flutter đang hiển thị màn hình nào.

### 2.4. Một owner playback và vòng đời rõ ràng (bắt buộc)

- Rust sở hữu một phiên core và một hàng lệnh có owner duy nhất. Mọi lệnh UI, MediaSession/Control Center, headset, notification, Cast/Link/Jam đi qua cùng queue có giới hạn, kiểm tra quyền và generation; không có owner phụ phụ thuộc vào repaint.
- `initialize`/khôi phục phiên gọi lặp an toàn; `shutdown` có idempotency, đánh dấu đóng, hủy tác vụ/lệnh cũ, ngăn decoder/Resume cũ khởi động lại, lưu vị trí trước khi dừng, giải phóng worker và join có giới hạn. Không giữ khóa khi gọi callback Dart/native; hủy Stream khi view bị dispose, không hủy audio engine vì đổi tab.
- Android Home/lock, mở Quick Settings, mất surface hay đổi kích thước không được dừng nhạc hoặc chờ GPU để đổi bài. Vuốt bỏ task thực sự theo hành vi Vyn hiện tại: tắt audio, dọn MediaSession/notification và callback cũ, lưu resume; không nhầm Home/lock với đóng task. Kiểm thử cả foreground-service start đang chờ, đóng khi buffering, mở lại ngay, tiến trình mới, system font/locale và cập nhật app. Không đánh dấu chỉ dựa vào một callback lifecycle.
- iOS AVAudioSession interruption, route change, background/lock và Control Center cùng trạng thái; không tự phát lại khi không có ý định hợp lệ. Native lifecycle/permission tách khỏi UI; không tự bật quyền hệ thống. Tùy khả năng OS, lưu thích hợp trước khi bị hệ thống kết thúc; không hứa bảo toàn phiên khi OS force-kill không cho callback.
- Artwork và thông tin media dùng cùng ID/generation. Khi bìa hợp lệ đến muộn chỉ cập nhật đúng bài hiện tại; bỏ kết quả cũ, giữ hình/theme nhất quán khi đổi nhanh. Background không render GPU hoặc chờ một frame mới để nhận lệnh.

### 2.5. Music, Video, Karaoke và PiP

- Music là chế độ phát bản nhạc; Video/MV là biến thể media có kiểm chứng của cùng bài/phiên khi nguồn cho phép. Song/Video switch chỉ hiện khi có biến thể hợp lệ, phản ánh loading/error rõ ràng; không mở video tùy tiện hoặc ngầm đổi song khi chưa sẵn sàng. Giữ vị trí hợp lý khi chuyển biến thể, có generation fence; xử lý chênh độ dài/timestamp, pause/seek/queue, không chạy song song hai audio engine.
- Karaoke là pane/trải nghiệm riêng dùng timestamp từ đúng stream đang phát; không phụ thuộc video, không mặc định chạy thêm video/decoder. Không reset lời hoặc animation vì mỗi tick vị trí. MV có fullscreen và PiP nếu nền tảng/nguồn/hardware cho phép; native fullscreen/orientation, safe area và khôi phục vị trí khi thoát, không CSS/rotation giả.
- Android PiP dùng API native phù hợp thiết bị; iOS chỉ dùng AVKit/PiP với lớp media hỗ trợ và cấu hình được phép, không giả định mọi Flutter Texture đều vào PiP được. Trường hợp không hỗ trợ: giữ fullscreen/mini-player phù hợp, hiện lý do ngắn gọn; không giả báo đã có PiP. UI PiP, audio focus và media controls đồng bộ cùng owner; một media session/audio clock. Kiểm thử đóng PiP, quay app, khóa máy, xoay, đổi bài và không phát trùng.
- Kiểm thử với tệp nhạc/video local do người dùng cung cấp có quyền sử dụng hoặc fixture tự tạo không chứa tác phẩm được bảo hộ. Metadata thành công không chứng minh media phát được. Không truy cập, tải, phát lại, tái tạo, tách audio từ nội dung bảo hộ từ nguồn không được cấp phép; không vượt DRM, premium, chính sách provider/ads hoặc thiết lập bảo mật. Chỉ bật tải xuống, chia sẻ lời, animated cover, nhận diện và các nguồn media trong giới hạn quyền sử dụng và API hợp lệ.

---

## 3. Clean Architecture và Riverpod

### 3.1. Vì sao chọn Riverpod?

Cả BLoC và Riverpod đều đủ khả năng làm Vyn.

| Tiêu chí | Riverpod | BLoC |
|---|---|---|
| Clean Architecture | Tốt | Tốt |
| Boilerplate | Ít hơn | Nhiều hơn |
| Dependency injection | Tích hợp sẵn | Thường cần tổ chức thêm |
| Theo dõi Rust Stream | Thuận tiện | Tốt |
| Event nghiệp vụ tường minh | Tùy cách tổ chức | Rất tốt |
| Cập nhật từng thành phần nhỏ | `select` | `BlocSelector` |
| Quản lý dữ liệu theo ID | Provider family | Cần tự tổ chức |

Em chọn **Riverpod** vì Vyn có rất nhiều nguồn dữ liệu độc lập, trong khi Rust đã sở hữu hệ thống xử lý lệnh và sự kiện nghiệp vụ.

Riverpod cũng hỗ trợ [theo dõi từng phần dữ liệu bằng select](https://riverpod.dev/docs/how_to/select).

### 3.2. Cấu trúc dự án

```text
vyn-mobile/
├── src/                         # Rust hiện tại
├── mobile/                      # Bản egui để đối chiếu
├── assets/                      # Tài nguyên gốc
├── locales/                     # Catalog ngôn ngữ
│
├── crates/
│   ├── vyn_core/
│   │   └── src/
│   │       ├── application/
│   │       ├── player/
│   │       ├── audio/
│   │       ├── catalog/
│   │       ├── library/
│   │       ├── downloads/
│   │       ├── lyrics/
│   │       ├── account/
│   │       ├── themes/
│   │       ├── integrations/
│   │       └── storage/
│   │
│   └── vyn_bridge/
│       └── src/
│           ├── api/
│           ├── dto/
│           ├── events/
│           └── generated/
│
├── flutter_app/
│   ├── android/
│   ├── ios/
│   ├── assets/
│   │   ├── icons/
│   │   ├── shaders/
│   │   └── illustrations/
│   ├── lib/
│   │   ├── app/
│   │   │   ├── bootstrap/
│   │   │   ├── router/
│   │   │   └── providers/
│   │   ├── core/
│   │   │   ├── bridge/
│   │   │   ├── errors/
│   │   │   ├── platform/
│   │   │   └── localization/
│   │   ├── design_system/
│   │   │   ├── colors/
│   │   │   ├── typography/
│   │   │   ├── icons/
│   │   │   ├── motion/
│   │   │   ├── glass/
│   │   │   ├── responsive/
│   │   │   └── components/
│   │   ├── features/
│   │   └── main.dart
│   ├── test/
│   └── integration_test/
│
└── docs/
    └── migration/
```

Mỗi feature tuân theo cấu trúc:

```text
features/player/
├── domain/
│   ├── entities/
│   ├── repositories/
│   └── usecases/
├── data/
│   ├── datasources/
│   ├── mappers/
│   └── repositories/
└── presentation/
    ├── controllers/
    ├── states/
    ├── screens/
    └── widgets/
```

Quy định kiến trúc:

- Domain là Dart thuần, không phụ thuộc Flutter, Riverpod hoặc mã sinh bởi FRB.
- Data chịu trách nhiệm kết nối Rust và chuyển đổi DTO.
- Presentation sử dụng Riverpod để điều phối UI.
- Widget không gọi trực tiếp bridge.
- Không viết lại cùng một nghiệp vụ ở cả Rust và Dart.
- Mã sinh tự động được cô lập, không chỉnh sửa thủ công.
- Rust dùng chung một implementation giữa hai ứng dụng trong thời gian migration.

### 3.3. Phân chia trạng thái

| State | Chủ sở hữu |
|---|---|
| Bài đang phát, vị trí thực, queue | Rust |
| Phiên đăng nhập | Rust |
| Downloads, cache | Rust |
| EQ và cấu hình âm thanh | Rust |
| Thông tin theme đã lưu | Rust |
| Dữ liệu hiển thị từng màn | Riverpod |
| Tab đang chọn, navigation | Flutter Router |
| Menu, popup, focus | Flutter |
| Tiến độ kéo player | AnimationController |
| Frame animation | Flutter Ticker |

Các provider quan trọng:

```text
coreSessionProvider
playbackProvider
currentTrackProvider
playbackPositionProvider
queueProvider
lyricsProvider
downloadsProvider
accountProvider
activeThemeProvider
connectivityProvider
searchResultsProvider
albumProvider
artistProvider
playlistProvider
```

Player, tài khoản và core session có vòng đời toàn ứng dụng. Màn chi tiết sử dụng provider theo ID và giải phóng khi không còn cần thiết.

---

## 4. Rust Bridge và hiệu năng

### 4.1. API công khai

Tạo API theo từng nhóm nghiệp vụ:

| Nhóm | API tiêu biểu |
|---|---|
| Core | `initialize`, `restoreSession`, `shutdown` (lifecycle, save, cancellation và join) |
| Player | `playTrack`, `pause`, `seek`, `next`, `previous`, `setMediaVariant` (Music/Video theo quyền/capability) |
| Queue | `getQueue`, `moveTrack`, `shuffle`, `setRepeat` |
| Discovery | `getHome`, `getExplore`, `getCharts` |
| Search | `search`, `getSuggestions`, `getHistory` |
| Library | `getLibrary`, `getPlaylist`, `setLike` |
| Audio | `setEqualizer`, `setSpeed`, `setEffects` |
| Downloads | `download`, `cancelDownload`, `removeDownload` |
| Lyrics | `getLyrics`, `selectSource`, `importLyrics` |
| Themes | `getThemes`, `applyTheme`, `updatePreferences` |
| Account | `getSession`, `signIn`, `signOut` |
| Events | `watchPlayer`, `watchQueue`, `watchDownloads` |

Mỗi nhóm sử dụng kiểu dữ liệu cụ thể, kết quả có phân loại lỗi và ID để đối chiếu yêu cầu.

Rust phát snapshot ban đầu khi đăng ký Stream, sau đó gửi các thay đổi. Mỗi sự kiện mang revision hoặc playback generation để loại bỏ kết quả cũ khi người dùng chuyển bài liên tục.

### 4.2. Tối ưu giao tiếp

- Không gọi Rust đồng bộ trên UI thread cho tác vụ nặng.
- Không gửi toàn bộ queue mỗi khi thời gian phát thay đổi.
- Không truyền ảnh bìa dạng byte liên tục.
- Không truyền frame video qua Dart Stream.
- Không rebuild toàn màn hình chỉ vì thanh tiến độ thay đổi.
- Không tạo audio engine mới khi đổi tab hoặc khôi phục Flutter view.

Đồng hồ Rust gửi mốc thời gian khoảng 4–10 lần mỗi giây khi cần. Flutter nội suy vị trí hiển thị theo frame, đồng bộ lại ngay khi seek, pause, buffering, thay đổi tốc độ hoặc chuyển bài.

Karaoke sử dụng timestamp chính xác từ audio engine và nội suy cục bộ để hiệu ứng tô từng chữ vẫn mượt ở màn hình 120 Hz.

---

## 5. Vyn Design System

Mọi thiết kế và review UI ở từng giai đoạn phải dùng **cả `frontend-design` và `impeccable`** theo quy định phần đầu. Trước khi mở rộng một feature, xem chuẩn Vyn hiện tại và cohort màn liên quan; chọn giải pháp có gu, không làm UI generic, kiểm tra ảnh thực/golden bố cục, theme sáng/tối/artwork, touch/accessibility, responsiveness và animation; chỉ chốt sau khi được review. Hai skill được áp dụng xuyên suốt cả implementation và review, không chỉ một lần ở design system.

### 5.1. Giữ nhận diện hiện tại

Giữ toàn bộ:

- Logo Vyn.
- Artwork, ảnh bìa và hình ảnh hiện có.
- 30 theme preset đang có trong repository.
- Theme tự cài đặt và theme cộng đồng.
- Màu nền lấy từ artwork.
- Light mode, dark mode, accent tùy chỉnh.
- Font Inter, DM Sans, Figtree, Google Sans Flex, Instrument Sans.
- 14 lựa chọn icon ứng dụng hiện có.
- Hệ thống ngôn ngữ và bản dịch hiện tại.
- Khả năng tùy chỉnh độ mờ, hình dạng, nền và animation theo theme.

Chuyển các thông số theme sang design token có kiểu dữ liệu rõ ràng trong Flutter.

### 5.2. Thiết kế lại 100% icon giao diện

Đây là yêu cầu bắt buộc của bản Flutter.

Sử dụng skill `frontend-design` và `impeccable` để thiết kế một bộ icon riêng mang nhận diện Vyn.

**Không sử dụng icon từ bất kỳ thư viện bên thứ ba nào.**

- Không Material Icons.
- Không Cupertino Icons.
- Không Lucide.
- Không Phosphor.
- Không Font Awesome.
- Không lấy SVG có sẵn rồi chỉnh sửa nhẹ.
- Không dùng SF Symbols thay cho icon điều khiển của Vyn.

Source hiện tại có 55 hằng số glyph trong module icon, ngoài ra còn có nhiều vector nhúng trực tiếp, icon riêng của theme và icon vẽ bằng code. Phải kiểm kê toàn bộ trước khi thiết kế; 55 glyph là số tham chiếu của bản kế hoạch gốc, phải đếm lại trên baseline 1.0.3 khi audit.

#### Định hướng mỹ thuật

- Hệ lưới vector 24 × 24.
- Độ dày nét cơ sở khoảng 1,8–2 logical pixel.
- Góc bo mềm và đầu nét tròn.
- Hình khối dễ nhận biết ở kích thước nhỏ.
- Trọng lượng thị giác đồng đều.
- Một số chi tiết đặc trưng lấy cảm hứng từ sóng âm, mặt đĩa và hình học logo Vyn.
- Phiên bản outline, selected, filled và animated khi cần.
- Hiệu chỉnh quang học riêng cho kích thước 16, 20, 24 và 32.

#### Danh mục phải tự vẽ

| Nhóm | Icon tiêu biểu |
|---|---|
| Navigation | Home, Explore, Search, Library |
| Playback | Play, Pause, Next, Previous, Stop |
| Queue | Shuffle, Smart Shuffle, Repeat, Repeat One |
| Reaction | Like, Dislike, Favorite, Pin |
| Audio | EQ, Volume, Mute, Stereo, Effects |
| Lyrics | Karaoke, Translate, Romanization, Sync |
| Library | Playlist, Album, Artist, History, Podcast |
| Offline | Download, Downloading, Cached, Offline |
| Device | Headphones, Speaker, Cast, AirPlay |
| Actions | Edit, Delete, Share, Sort, Filter, More |
| Settings | Toàn bộ nhóm cài đặt |
| Status | Error, Warning, Success, Loading, Empty |
| Advanced | Jam, Recognize, Transfer, Recap, Link |

Tạo bộ `VynIcon`, `VynIconData`, `VynAnimatedIcon` và kho vector riêng.

Icon tĩnh dùng đường vector tự vẽ và cache. Icon cần biến đổi hình dạng sử dụng `CustomPainter` với các điểm điều khiển tương thích.

Theme có thể thay đổi màu, tỷ lệ và độ đậm của bộ icon Vyn. Các đường icon bên thứ ba trong theme không được dùng để thay thế bộ icon chính. Giữ nguyên dữ liệu theme gốc để bảo toàn khả năng đọc và xuất lại.

Logo dịch vụ, logo thương hiệu và biểu tượng hệ thống bắt buộc được phân loại riêng.

Trước khi mở rộng toàn bộ bộ icon, dựng bảng mẫu gồm navigation, playback, reaction và settings trên cả nền sáng, nền tối và nền artwork để kiểm tra tính đồng nhất.

---

## 6. Liquid Glass

### iOS 26 trở lên

Tạo component native bằng Swift và UIKit, sử dụng `UIGlassEffect` thông qua Flutter Platform Views.

Flutter chịu trách nhiệm bố cục, icon, nội dung, gesture và animation của Vyn. Native cung cấp lớp vật liệu kính.

Apple cung cấp [UIGlassEffect](https://developer.apple.com/documentation/uikit/uiglasseffect), Flutter hỗ trợ [nhúng UIView native](https://docs.flutter.dev/platform-integration/ios/platform-views).

### Android và iOS cũ

Xây dựng `VynGlass` bằng shader Flutter:

- Background blur.
- Khúc xạ nhẹ ở cạnh kính.
- Highlight theo hình dạng.
- Viền sáng có độ dày thay đổi.
- Màu kính thích ứng với artwork.
- Đổ bóng mềm.
- Hiệu ứng phản hồi khi chạm.
- Điều chỉnh độ trong theo theme.

### Các vị trí sử dụng

| Thành phần | Cách sử dụng |
|---|---|
| Bottom navigation | Kính nổi |
| Mini player | Kính kết hợp artwork |
| Search | Thanh kính dạng capsule |
| Now Playing | Nhóm điều khiển nổi |
| Context menu | Kính thích ứng nền |
| Popup | Kính và lớp dim |
| Bottom sheet | Kính theo theme |
| Volume overlay | Kính dạng capsule |

Thử nghiệm sớm khả năng lấy hình nền Flutter phía sau lớp kính native, đồng bộ chuyển động, clipping và thứ tự hiển thị popup.

Nếu native glass không đạt yêu cầu trên một component, component đó chuyển sang shader Flutter. Ghi rõ thành phần nào sử dụng kính Apple thật và thành phần nào mô phỏng.

Hỗ trợ tùy chọn giảm độ trong suốt, tắt kính và giao diện tương phản cao. Giữ đúng quy tắc Vyn đang dùng: popup Search không có lớp đen đè toàn màn hình; kính trong/blur thật hoặc shader theo theme, không thay bằng khối đen đặc. Mỗi component có trạng thái fallback tương phản đủ; ưu tiên không xếp nhiều lớp blur gây tốn pin.

---

## 7. Responsive toàn diện

Đây là yêu cầu nghiệm thu cho **mọi màn hình**, bao gồm popup, menu và các tính năng ít sử dụng.

### 7.1. Hệ thống kích thước

Sử dụng kích thước vùng hiển thị thực tế từ `LayoutBuilder`, safe area, keyboard inset và thông tin màn hình gập.

| Chiều rộng khả dụng | Bố cục |
|---|---|
| Dưới 360 | Điện thoại rất nhỏ, ưu tiên nội dung chính |
| 360–479 | Điện thoại tiêu chuẩn |
| 480–599 | Điện thoại lớn, cửa sổ nhỏ |
| 600–839 | Tablet nhỏ, màn hình gập mở |
| 840–1199 | Tablet lớn, bố cục hai vùng |
| Từ 1200 | Tablet ngang, bố cục nhiều vùng |

Không nhân cỡ chữ theo tỷ lệ chiều rộng thiết bị. Không dùng cách phóng to toàn bộ UI điện thoại lên tablet.

### 7.2. Typography

| Thành phần | Điện thoại | Tablet |
|---|---:|---:|
| Page title | 29 | 30–32 |
| Section title | 22 | 22–24 |
| Song title | 16 | 16–17 |
| Artist | 14 | 14–15 |
| Navigation | 12 | 12–13 |
| Body | 15–16 | 15–16 |

Các thông số trên là kích thước cơ sở. Vẫn tôn trọng cỡ chữ trợ năng của người dùng và font theme.

Khi chữ lớn, ưu tiên tăng chiều cao hàng, xuống dòng, đổi bố cục và cho phép cuộn. Không ép nhỏ chữ để che lỗi overflow.

### 7.3. Điện thoại

```text
┌───────────────────────────┐
│ Vyn              ⚙    ○   │
│                           │
│ Home                      │
│                           │
│ [Moods] [Chill] [Focus]   │
│                           │
│ Listen again              │
│ ┌────────┐ ┌────────┐     │
│ │ Cover  │ │ Cover  │ ... │
│ └────────┘ └────────┘     │
│                           │
│ Recommended               │
│ ───────────────────────   │
│ ┌───────────────────────┐ │
│ │ Art   Song      ▶  »  │ │
│ │ Home Explore Search … │ │
│ └───────────────────────┘ │
└───────────────────────────┘
```

- Giữ Discovery first.
- Bìa album không bị kéo giãn.
- Thanh điều hướng và mini player nằm trong vùng an toàn.
- Menu và popup không bị bàn phím che.
- Màn nhỏ chuyển hành động phụ vào overflow khi cần.
- Vùng chạm tối thiểu 48 × 48 logical pixel.

### 7.4. Tablet

```text
┌───────────────────────────────────────────────────────┐
│ Vyn        │ Home                       │ Now Playing │
│            │                            │             │
│ Home       │ Moods                      │   Artwork   │
│ Explore    │                            │             │
│ Search     │ ┌────┐ ┌────┐ ┌────┐       │ Song title  │
│ Library    │ │    │ │    │ │    │       │ Artist      │
│            │ └────┘ └────┘ └────┘       │             │
│ Playlists  │                            │ Up next     │
│ Downloads  │ Listen again               │ Track 01    │
│            │                            │ Track 02    │
│ Settings   │                            │ Track 03    │
├────────────┴────────────────────────────┴─────────────┤
│ Artwork    Song           Playback        Volume      │
└───────────────────────────────────────────────────────┘
```

- Từ 600 sử dụng navigation rail khi đủ chiều cao.
- Từ 840 sử dụng sidebar và nội dung chính.
- Từ 1200 cho phép thêm panel Now Playing hoặc Queue bên phải, có thể thu gọn.
- Giới hạn chiều rộng nội dung đọc và form settings.
- Grid tự tăng số cột theo không gian.
- Popup mở cạnh vị trí nhấn khi đủ chỗ.
- Settings có danh mục bên trái và nội dung bên phải.
- Album và playlist có vùng artwork riêng khi đủ rộng.

### 7.5. Now Playing trên tablet

```text
┌─────────────────────────────────────────────────┐
│                                                 │
│    ┌────────────────┐       Lyrics              │
│    │                │                           │
│    │    Artwork     │       Previous line       │
│    │                │       Current line        │
│    │                │       Next line           │
│    └────────────────┘                           │
│                                                 │
│    Song title               Queue / Related     │
│    Artist                                       │
│                                                 │
│    ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━     │
│              Previous   Play   Next             │
└─────────────────────────────────────────────────┘
```

Giữ artwork, lyrics và điều khiển cân đối. Không để ảnh bìa chiếm hết màn hình hoặc phần lời trống vô lý.

Khôi phục đúng vị trí cuộn, bài hát, tab, nội dung nhập và trạng thái player khi xoay thiết bị, mở màn hình gập hoặc thay đổi kích thước cửa sổ.

---

## 8. Hệ thống Animation

### 8.1. Giữ toàn bộ animation đang có

Lập danh mục animation từ source Rust, ghi lại video tham chiếu trước khi port và đối chiếu chuyển động ở nhiều mốc thời gian.

| Animation hiện tại | Yêu cầu |
|---|---|
| Chuyển tab | Giữ hướng và thời lượng cơ sở 320 ms |
| Chuyển Settings | Giữ chuyển động khoảng 280 ms |
| Mini player xuất hiện | Giữ 240 ms theo cấu hình hiện tại |
| Mini player đóng | Giữ 200 ms theo cấu hình hiện tại |
| Chuyển bài | Giữ chuyển artwork, metadata và màu |
| Vuốt mở player | Giữ theo ngón tay và khả năng đảo chiều |
| Đĩa nhạc | Giữ xoay, dừng và tương tác |
| Lyrics, karaoke | Giữ đồng bộ và chuyển dòng |
| Background shader | Giữ chuyển màu, chuyển động và theme |
| Pull to refresh | Giữ đầy đủ các trạng thái |
| Resume popup | Giữ animation vào và ra |
| Confirmation | Giữ animation và chỉ nhận một quyết định |
| Danh sách | Giữ thêm, xóa và thay đổi vị trí |
| iOS back | Giữ interactive swipe và cancel |
| Loading | Giữ hiệu ứng hiện tại theo từng màn |

Các animation khác phát hiện trong quá trình kiểm kê cũng phải được đưa vào danh mục. Thời lượng hiện tại là điểm xuất phát, đối chiếu video baseline thực tế; không đẩy nhanh tới mức người dùng gần như không nhìn thấy chuyển động.

### 8.2. Animation bổ sung

| Thành phần | Hiệu ứng đề xuất | Thời lượng cơ sở |
|---|---|---:|
| Button press | Scale nhẹ và phản hồi sáng | 90–140 ms |
| Popup | Fade, scale từ điểm mở | 180–240 ms |
| Context menu | Mở từ anchor, co về khi đóng | 180–220 ms |
| Dropdown | Expand, fade và xoay chevron | 180 ms |
| Bottom sheet | Trượt theo spring, kéo để đóng | 260–360 ms |
| Dialog | Scale, fade, background dim | 220 ms |
| Snackbar | Trượt nhẹ, fade, hỗ trợ Undo | 180–250 ms |
| Like | Biến đổi outline thành filled | 240–320 ms |
| Play/Pause | Morph hình học | 180–220 ms |
| Shuffle, Repeat | Chuyển trạng thái icon | 180–240 ms |
| Slider | Thumb mở rộng khi chạm | 120–180 ms |
| Switch | Chuyển vị trí và màu | 180–220 ms |
| Search | Mở thanh tìm kiếm, chuyển focus | 240–300 ms |
| Filter chip | Chuyển nền, màu, kích thước | 160–220 ms |
| Album → Detail | Shared artwork transition | 300–400 ms |
| Queue reorder | Dịch chuyển hàng bằng spring | Theo gesture |
| Download | Progress ring và dấu hoàn tất | Theo tiến độ |
| Theme change | Nội suy màu và nền | 350–500 ms |
| Empty → Content | Fade kết hợp dịch chuyển nhẹ | 180–250 ms |
| Error → Retry | Chuyển trạng thái liên tục | 160–220 ms |
| Network banner | Trượt vào và tự thu gọn | 200–260 ms |
| Tablet sidebar | Mở rộng, thu gọn, tái bố cục | 240–320 ms |

### 8.3. Hiệu ứng đặc trưng của Vyn

**Mini player → Now Playing** là chuyển động quan trọng nhất của ứng dụng.

Khi người dùng kéo lên:

1. Artwork di chuyển liên tục từ mini player đến vị trí mở rộng.
2. Góc bo thay đổi theo tiến độ kéo.
3. Nền chuyển dần sang màu của bài hát.
4. Tên bài hát chuyển vị trí và kích thước.
5. Các điều khiển mở rộng dần.
6. Navigation dock biến mất theo chuyển động.
7. Khi thả tay, vận tốc và vị trí quyết định mở tiếp hay thu lại.

Người dùng có thể đảo chiều bất cứ lúc nào mà không bị giật hoặc reset animation.

**Quy tắc chung**

- Animation không được chặn thao tác tiếp theo.
- Hỗ trợ thay đổi tốc độ và tắt animation trong Settings.
- Tôn trọng Reduce Motion của hệ điều hành.
- Dừng animation ở màn hình không hiển thị.
- Không phát lại hiệu ứng chuyển bài vì cập nhật thời gian phát.
- Không animation toàn bộ danh sách mỗi lần dữ liệu refresh.
- Đồng bộ gesture và animation theo refresh rate thực tế.

### 8.4. Cổng nghiệm thu motion xuyên suốt từng feature (không chờ giai đoạn 13)

- **Mọi thay đổi có ý nghĩa về height/width/bố cục** (header/dock, thanh tìm kiếm, mở rộng settings, chip, list section, panel, keyboard, trạng thái đơn/đa cột, chuyển theme) phải nội suy kích thước và vị trí thật, kết hợp fade/crossfade khi phù hợp. Không nhảy kích thước một frame, không chỉ crossfade để che layout sai; giữ vùng chạm, safe area và scroll anchor.
- **Popup, menu, bottom sheet** đều có vào và ra, vị trí anchor hợp lý, chiều cao thích ứng với nội dung/bàn phím, đóng bằng gesture/back/cancel mượt. Tương tác mới không bị khóa; animation có thể đảo chiều giữa chừng từ đúng vị trí/opacity hiện tại, không nhảy về đầu. Search popup không dùng black overlay.
- **Dữ liệu** loading→cached/content/empty/error, refresh, thêm/xóa/reorder danh sách, đổi artwork/title/artist/màu khi đổi bài: chỉ fade/crossfade phần thực sự đổi, không phát animation cả title/header hoặc list khi chỉ đổi chip, không flash hình cũ/khung trắng. Kết quả đến trễ phải loại đúng revision. Pull-to-refresh có indicator loading native-like không viền, không toast cho refresh; offline banner theo theme/liquid glass đẩy bố cục, dữ liệu cache còn đọc; reconnect thu gọn và retry metadata đúng phạm vi, không tự phát/tải nhạc.
- Thời lượng cơ sở rõ ràng, chủ yếu **180–360 ms** cho transition có ý nghĩa, theme/change dài **350–500 ms**; mini player → full/cover morph theo tiến độ tay, có thể đảo chiều bất cứ lúc nào. Giữ feedback chạm nhanh 90–140 ms nhưng không biến mọi transition thành quá nhanh. Không animation liên tục cho mỗi frame cuộn/từng tick progress; không vẽ background khi không hiển thị.
- Mỗi feature phải có `MOTION_SPEC` trước khi làm: trigger, property/curve/duration, enter/exit, interruption/reverse/cancel, data handling, fallback Reduce Motion, cách đo. Kiểm tra ảnh/golden hoặc frame diff tại 0/25/50/75/100%, giữa chừng đổi hướng/cancel, đặc biệt artwork/mini↔full morph, popup/sheet, thay đổi height/width, list diff; quay video thực tốc độ và slow-motion trên thiết bị thật 60/120 Hz, ghi frame trễ, không dùng cảm giác thay bằng số liệu. Tôn trọng Reduce Motion (tắt chuyển động hình học mạnh, trạng thái vẫn rõ/fade ngắn hoặc cập nhật tức thì), Dynamic Type/tương phản/assistive focus.
- Chỉ đóng feature gate khi motion spec và test/bằng chứng phù hợp đã có. Giai đoạn 13 là rà soát tổng thể thêm, không nơi trì hoãn animation. Không ép tất cả phần tử cùng animation nếu chẳng thay đổi trạng thái.

---

## 9. Chuyển đổi toàn bộ màn hình

Mỗi nhóm phải bao gồm màn hình chính, màn chi tiết, trạng thái, popup, menu, gesture, accessibility và mọi hành động liên quan.

| Nhóm | Phạm vi chuyển đổi |
|---|---|
| Startup | Splash, khởi tạo, khôi phục phiên, lỗi khởi động |
| Home | Moods, đề xuất, Listen Again, shelves, refresh |
| Explore | Charts, quốc gia, thể loại, new releases |
| Search | Suggestions, history, scope, filters, kết quả, tìm kiếm bằng liên kết |
| Album | Artwork, metadata, danh sách, hành động |
| Artist | Trang nghệ sĩ, bài hát, albums, related, library |
| Playlist | Chi tiết, tìm kiếm, sort, chỉnh sửa, ảnh bìa, reorder |
| Library | Playlists, saved, liked, albums, artists, podcast, history, uploads |
| Local library | File local, import, playlist local, tìm kiếm |
| Downloads | Hàng đợi, tiến độ, retry, hủy, xóa, offline |
| Cached Library | Danh sách nhạc lưu cache riêng biệt |
| Recognized | Lịch sử nhận diện nhạc |
| Recap | Thống kê, chi tiết, xuất ảnh |
| Mini Player | Artwork, metadata, progress, điều khiển, gesture |
| Now Playing | Artwork, title/artist, Music/Video switch, MV fullscreen/PiP, transport, volume, credits; Karaoke là pane riêng |
| Lyrics | Đồng bộ, karaoke, dịch, phiên âm, chỉnh sửa và import |
| Queue | Up Next, chọn nhiều, kéo thả, Undo, radio |
| Related | Bài hát liên quan và đề xuất |
| Comments | Đọc, phản hồi, phân trang, tương tác |
| Audio | Equalizer, preset, effects, tốc độ, âm thanh từng bài |
| Account | Đăng nhập, profile, quản lý phiên và quyền |
| Themes | Presets, marketplace, import, preview, chỉnh sửa |
| Appearance | Font, màu, artwork, shader, glass, animation |
| App icons | Toàn bộ lựa chọn launcher hiện có |
| Settings | Toàn bộ danh mục có khả năng áp dụng trên mobile |
| Integrations | Last.fm, ListenBrainz, Spotify và các kết nối hiện có |
| Device | AirPlay, Chromecast, chọn đầu ra |
| Jam | Tạo phòng, tham gia, thành viên, đồng bộ |
| Aeri Link | Pairing, kết nối, điều khiển và đồng bộ |
| Recognition | Microphone, nhận diện, kết quả, lỗi |
| Transfer | Chuyển playlist, so sánh, tiến độ |
| Updates | Kiểm tra phiên bản, cập nhật phù hợp nền tảng |
| About | Giới thiệu, giấy phép, thông tin phiên bản |

Danh sách này là phạm vi khởi đầu. Phải truy vết toàn bộ `Page`, `Action`, `Dialog`, `LibTab`, `NpTab`, Settings và các entry point native trước khi chốt tổng số chức năng.

Mỗi màn hỗ trợ các trạng thái phù hợp:

- Initial loading.
- Cached content.
- Refreshing.
- Empty.
- Partial content.
- Offline.
- Error và Retry.
- Permission denied.
- Signed out.
- Success.
- Optimistic update và rollback.
- Pagination.
- Request bị hủy hoặc kết quả đến muộn.

---

## 10. Tích hợp upstream mới và bản sửa lỗi

### 10.1. Ba nguồn đối chiếu

| Nguồn | Mốc đã kiểm tra |
|---|---|
| Vyn Mobile ổn định 1.0.3 (tag `v1.0.3`) | `c4d2b3235a829e02ae1ecddc76b78ca999632435` |
| [Aeri desktop](https://github.com/grapedjuice/aeri) | `faef39ac07b8fe8100818aeb38e3605bc995883f` (30/12/2026, lịch sử bản 0.5.2) |
| [Aeri Mobile](https://github.com/grapedjuice/aeri-mobile) | `db1d36eddd98da333eb61b4390435a7156212cb1` (30/12/2026, Android alpha 0.0.3) |

HEAD công khai của hai upstream đã được xác minh bằng `git ls-remote`, khớp hai commit ở trên. Đã đối chiếu README chính thức, 50 tiêu đề commit mới nhất mỗi kho và một số điểm mã nguồn cho Video/PiP. Đây là bằng chứng kiểm kê sơ bộ, không phải kết quả QA hoặc đối chiếu đủ từng hành vi. Khi triển khai giai đoạn 0, ghi thêm nguồn/version và trạng thái từng mục; các commit phía sau mốc ghim phải được quản lý theo từng đợt, không khiến phạm vi migration thay đổi liên tục.

Aeri desktop sử dụng Rust, Aeri Mobile có logic Kotlin riêng. Chuyển các hành vi phù hợp của cả hai vào Rust Core của Vyn, giữ adapter native khi hành vi phụ thuộc hệ điều hành.

### 10.2. Những cập nhật cần kiểm tra và tích hợp

Em đã kiểm tra lịch sử commit gần đây của hai dự án. Các nhóm sau cần được đối chiếu với implementation hiện tại trước khi quyết định phần code cần bổ sung.

| Nhóm | Tính năng và bản sửa lỗi cần rà soát |
|---|---|
| Radio | Bật radio không phát lại bài đang nghe |
| Queue | Add to queue đứng trước autoplay |
| Shuffle | Shuffle toàn bộ playlist, kể cả phần chưa tải |
| Smart Shuffle | Hiển thị nguồn bài hát được đề xuất |
| Playback | Khôi phục stream khi kết nối bị ngắt giữa bài |
| Audio quality | Chọn chất lượng nguồn, normalization và reconnect |
| Audio output | Xử lý âm thanh khi chuyển thiết bị phát |
| Downloads | Smart Downloads và tự lưu lời bài hát |
| Download errors | Một bài lỗi không làm dừng toàn bộ tiến trình |
| Library | Cached, Recognized, play counts, tải từng phần |
| Playlist | Ảnh bìa tùy chỉnh, reorder liên tiếp, đánh số bài |
| Uploads | Xóa nhiều bài đã upload |
| Artist | Hiển thị nhạc của nghệ sĩ đã có trong thư viện |
| Search | Top result và nhận diện liên kết Markdown |
| Settings | Tìm kiếm cả nội dung nút trong hàng cài đặt |
| Lyrics | Word timing, nguồn theo âm tiết, quy tắc không dịch |
| Now Playing | Ẩn metadata tùy chọn, wrap tiêu đề dài, tối ưu khoảng trống |
| Themes | Community themes, tab mới, background lights chuyển động |
| Aeri Link | Đồng bộ cài đặt và sửa xung đột media control |
| Android Auto | Điều khiển trên màn hình xe |
| Remote | Điều khiển từ ứng dụng và thiết bị bên ngoài |
| Account | Chọn tài khoản Google hiện có trên thiết bị |
| Jam | Xử lý lỗi khi tham gia phòng trên Android cũ |
| Discord | Đánh giá và tích hợp hành vi mobile khi SDK hỗ trợ |
| Localization | Đồng bộ các key và bản dịch mới |

Ví dụ hai thay đổi gần nhất đã xác minh là [tận dụng khoảng trống cạnh artwork cho lyrics](https://github.com/grapedjuice/aeri/commit/faef39ac07b8fe8100818aeb38e3605bc995883f) và [giữ bài đang phát khi bật radio](https://github.com/grapedjuice/aeri-mobile/commit/db1d36eddd98da333eb61b4390435a7156212cb1).

Đây là danh mục kiểm tra ban đầu, chưa phải kết luận Vyn đang thiếu toàn bộ các mục trên.

### 10.3. Quy trình đồng bộ

Với mỗi tính năng hoặc bug fix:

1. Kiểm tra commit và hành vi upstream.
2. Đối chiếu code Vyn hiện tại.
3. Phân loại đã có, có một phần, thiếu, bị lỗi hoặc không áp dụng.
4. Viết regression test cho lỗi có thể tái hiện.
5. Tích hợp thay đổi vào core hoặc adapter phù hợp.
6. Kết nối đầy đủ Flutter UI.
7. Kiểm thử trên Android và iOS riêng biệt.

Không áp dụng nguyên bản những thay đổi chỉ dành cho cửa sổ Windows, Linux, system tray hoặc desktop shell.

Giữ rõ sự khác nhau giữa **Download**, **Save to Playlist**, **Save Copy** và **Cached**. Chỉ tải xuống hoặc lưu bản media có quyền sử dụng; không lấy metadata làm bằng chứng đã tải hoặc phát được.

### 10.4. Ma trận parity bổ sung đã thống nhất (ưu tiên)

Các hàng dưới đây là điều kiện cần kiểm kê/kiểm thử, **không mặc định là Vyn thiếu**. Mỗi hàng tách kết quả Android, iOS, phiên bản upstream, source/commit đã đọc, hành vi trước/sau và giới hạn quyền. Không tự thêm ngoài phạm vi 100% tính năng phù hợp; mục không áp dụng cần ghi lý do, không âm thầm loại bỏ.

| Ưu tiên | Nhóm | Điều kiện parity phải kiểm tra |
|---|---|---|
| P0 | Rust Core và lifecycle | Một owner, shutdown/join, late response fence; Play/Pause/Next/Previous/Seek từ nền/khóa màn hình, cover và media revision, swipe bỏ task Android, resume và đổi thiết bị; regression của v1.0.3. |
| P0 | Dữ liệu, bảo mật, phát hành | Nhập cấu hình có phiên bản, giữ dữ liệu, rollback; Android API 26 ARMv7/ARM64, iOS/iPadOS 17.0+, signing/ABI/update chính xác; OAuth chính thức cho ID thử nghiệm, không dùng khóa/cookie của upstream. |
| P1 | Radio và Queue | Radio không khởi động lại bài đang phát (`db1d36eddd`), Add to queue trước autoplay (`277193ec81`), phân biệt provenance sau restart (`c06c5b6663`), shuffle toàn playlist cả các trang chưa tải (`4be885ae07`), Reshuffle Radio đủ bài có thể đổi; manual/pinned/Jam/mixed/current/history giữ nguyên. Không có thao tác làm thay đổi nguồn autoplay trái ý. |
| P1 | Player | Music/Video switch, MV fullscreen + native PiP, Karaoke riêng; A–B repeat, repeat, sleep timer kết thúc/fade, skip silence, gapless/crossfade, khôi phục khi kết nối yếu, data saver/metered quality, trạng thái giải mã/codec/bitrate và waveform khi nguồn đủ dữ liệu. |
| P1 | Audio và thiết bị | EQ 10 band/preset/AutoEq hỗ trợ nếu khả thi với dữ liệu được phép, lưu theo đầu ra và theo bài, crossfeed/mono/balance/night, normalization (`7a055598bc`), speed/pitch/reverb; đổi loa/tai nghe/Bluetooth không ngắt ngoài ý muốn; không tuyên bố mức bitrate hoặc lossless nếu chưa đo. |
| P1 | Library/Downloads | Local/guest likes & playlist theo hành vi Aeri Mobile, không trộn tự động với tài khoản; chỉ sync khi có quyền/chọn rõ. Save Queue as Playlist, playlist ảnh bìa riêng, Find/Sort/multi-select/drag/reorder, số track; Cached khác Downloads; Smart Downloads opt-in, Wi-Fi-only/auto-like/lyrics TTL, lỗi từng mục không phá queue, tải/import chỉ media được phép. Import/export M3U/CSV/Apple XML theo metadata/nguồn hợp lệ, không mặc định mở media. |
| P1 | Lyrics/Recognition | Chọn thứ tự nguồn, fallback, word/syllable timing, phiên âm/dịch hợp lệ, ngôn ngữ không dịch, offset chung/từng bài, Back to current line, landscape karaoke, copy/share phần lời khi được phép; tải lời bị thiếu quyền thì báo rõ. Nhận diện microphone dùng quyền và luồng hợp lệ; lưu Recognized chỉ theo kết quả thực. |
| P2 | Discovery/Search/Artist | Speed dial, ẩn/sắp xếp Home sections, Listen Again, Top Result, link Markdown, charts/quốc gia, nhạc nghệ sĩ đã có trong library, search history; ẩn nội dung explicit/ẩn song/artist theo đúng phạm vi. |
| P2 | Theme/Now Playing | Giữ 30 preset, font, icon Vyn; optional ẩn title/player-bar, wrap tiêu đề, nguồn phát playlist/radio/Smart shuffle, tận dụng khoảng trống lyrics, theme marketplace xem trước/cài/xóa/tìm/rating/report/moderation với endpoint được cấp quyền, animated cover chỉ tài nguyên hợp lệ; Material You khi phù hợp. |
| P2 | Native và tích hợp | Widgets Android, Quick Settings tile playback/recognition, shortcut app icon và tùy chỉnh notification buttons; Android Auto voice/search/controls; iOS CarPlay nếu đủ entitlement (không tuyên bố hỗ trợ nếu chưa có), AirPlay/Cast/DLNA/FCast nếu thiết bị/API hỗ trợ, Link/Jam/scrobble qua service có quyền, opt-in thông báo release nghệ sĩ và backup thủ công/theo tuần (không đưa bí mật vào file mặc định). Sing/vocal reduction của desktop cần đánh giá riêng thiết bị/model được phép, không giả tính năng hoặc xử lý nội dung bảo hộ ngoài quyền. |

**Bằng chứng video:** desktop tại commit ghim có Song/Video trong `src/ui/nowplaying.rs` (điều kiện khoảng dòng 402–459), fullscreen và PiP ở [`src/ui/actions.rs`](https://github.com/grapedjuice/aeri/blob/faef39ac07b8fe8100818aeb38e3605bc995883f/src/ui/actions.rs) khoảng dòng 1114–1165, [`src/ui/mini.rs`](https://github.com/grapedjuice/aeri/blob/faef39ac07b8fe8100818aeb38e3605bc995883f/src/ui/mini.rs), key fullscreen/PiP trong locale. Android upstream README mô tả lựa chọn bản album, bỏ đoạn không nhạc và lyrics ngang; manifest/MainActivity/NowPlayingLayer được kiểm tra sơ bộ chưa cho thấy PiP video thực sự. Vì anh đã chốt Music/Video + MV PiP/fullscreen riêng, Vyn lấy đó làm yêu cầu nghiệm thu, không gán nó là tính năng đã xác minh của Android upstream.

**Không áp dụng nguyên xi:** khay desktop, taskbar thumbnail, titlebar/Mica/Acrylic, always-on-top window, XWayland/Hyprland tiling, resize/monitor desktop, shortcut chuột/bàn phím dành cho PC, installer portable/nightly. Chỉ chuyển ý nghĩa phù hợp sang navigation, media controls, PiP, accessibility và cập nhật mobile. Không port decoder/driver đặc thù Windows/Linux/macOS sang điện thoại nếu không tương thích.

**Nguồn và giấy phép:** hai repository công khai ghi GPL-3.0; trước khi nhập code, kiểm tra LICENSE, dependency, theme/vector/font/model/asset và nghĩa vụ ghi công/cung cấp source khi phân phối. Không sao chép logo/asset hạn chế quyền, không lấy token hoặc private endpoint/key của Aeri (lyrics proxy, Jam, Discord, OAuth, theme...). Mọi kết nối bên thứ ba phải có nguồn được cấp quyền, consent cần thiết, mô tả dữ liệu gửi đi và trạng thái lỗi/không hỗ trợ trung thực; không tự động đồng bộ, upload hoặc mở khóa quyền. Chỉ dùng dịch vụ và dữ liệu trong phạm vi quyền hợp lệ.

---

## 11. Native integration và bảo toàn dữ liệu

### Android

Chuyển từ `NativeActivity` hiện tại sang Flutter host, giữ hoặc thích ứng các thành phần:

- Playback foreground service.
- MediaSession.
- Notification controls.
- Audio focus.
- Bluetooth và headset.
- Android Auto.
- File picker và storage permissions.
- Launcher icon switching.
- Google authentication.
- Deep links.
- Network monitoring.
- Background playback.

### iOS

Tích hợp Flutter host với:

- AVAudioSession.
- Background audio.
- MPNowPlayingInfoCenter.
- MPRemoteCommandCenter.
- AirPlay.
- Control Center.
- Dynamic Island và Live Activities nếu có chức năng tương ứng.
- UIKit Liquid Glass.
- Document picker.
- Google authentication.
- Keychain.
- Alternate app icons.
- Deep links.

### Bảo toàn dữ liệu

Giữ khả năng đọc dữ liệu cũ của Vyn:

- `app.ron` và cấu hình đã lưu.
- Phiên đăng nhập.
- Playlist local.
- Downloads.
- Cache.
- Lịch sử nghe.
- Lịch sử tìm kiếm.
- Danh sách yêu thích.
- Queue và vị trí đang nghe.
- Theme và icon lựa chọn.
- Cấu hình EQ từng bài.
- Lyrics đã chỉnh sửa.
- Cấu hình kết nối thiết bị.

Migration dữ liệu phải có phiên bản, chạy lặp an toàn, kiểm tra được kết quả và có khả năng phục hồi nếu thất bại.

Bản Flutter thử nghiệm sử dụng application ID riêng để chạy cạnh bản Rust. Chỉ dùng application ID và signing identity hiện tại khi kiểm thử nâng cấp và chuyển sang phát hành chính thức.

### 11.1. Ràng buộc phiên bản, dữ liệu và ứng dụng thử nghiệm

- Baseline công khai Vyn 1.0.3 đã kiểm tra manifest/script: Android `minSdkVersion=26 (Android 8)`, `targetSdkVersion=36`, hai ABI `arm64-v8a` và `armeabi-v7a`; iPhone/iPad `MinimumOSVersion=17.0`. 1.1.0 phải giữ phạm vi hỗ trợ này trừ khi anh phê duyệt khác sau kiểm chứng. Flutter/FRB/plugin/artifact native cần kiểm tra hỗ trợ API/ABI sớm, đặc biệt J7/Android 8 ARMv7; không tăng min OS để giải quyết bug và không lấy SDK/versions Kotlin upstream làm mặc định Flutter. iOS 26+ mới dùng Apple glass thật, iOS 17–25 fallback; PiP qua capability.
- Sau khi gửi bản kế hoạch này, tạo một checkout/branch migration riêng từ stable 1.0.3, không sửa nhánh/stable/đang làm việc của người dùng. Không push, tag, cài đè hoặc publish 1.1.0 trước nghiệm thu và phê duyệt phát hành. Giữ đường quay lại bản egui và backup migration.
- ID thử nghiệm độc lập có sandbox và signing/OAuth riêng, do đó không thể đọc tự động sandbox Keychain/Keystore của stable. Chỉ dùng fixture hoặc bản export đã được người dùng cấp quyền, import có schema/version/kiểm tra toàn vẹn, atomic/backup/retry idempotent; không đọc hoặc xuất bí mật vô điều kiện. Google OAuth dùng SDK/flow chính thức, cấu hình đúng bundle ID/package/signature, xin quyền tối thiểu; không bê cookie/secret của upstream, không log token/copy kho khóa sang môi trường thử nghiệm. Nếu session không thể chuyển hợp lệ thì yêu cầu đăng nhập lại, không tuyên bố đã khôi phục.
- Kiểm thử upgrade same app ID và release signing trên môi trường/thiết bị QA riêng trước khi dùng stable; so số lượng playlist/history/downloads/recognized, queue+resume, theme/icon/EQ/lyrics và lỗi migration trên bản sao. Version public 1.1.0 và build/versionCode phải tăng đúng hệ điều hành, giữ update signer/ABI. Không downgrade cưỡng bức (OS có thể chặn): rollback source/build hoặc backup-restore đúng phiên bản dữ liệu.
- Backup thủ công hoặc lịch tùy chọn chỉ chứa dữ liệu được phép và mặc định không chứa đăng nhập, secret hay địa chỉ nguồn nguyên vẹn. Với mỗi dịch vụ, nêu rõ dữ liệu gửi đi và trạng thái khi thiếu cấu hình/quyền. Không dùng API key riêng của upstream nếu không có cấp quyền.

Không chạy hai audio engine cùng lúc trong một ứng dụng.

---

## 12. Lộ trình triển khai

| Giai đoạn | Công việc | Điều kiện hoàn thành |
|---|---|---|
| 0 | Kiểm kê toàn bộ Vyn 1.0.3 + hai upstream ở commit ghim | Có danh mục màn hình, chức năng, icon, animation, chênh lệch/bugfix/giấy phép, trạng thái Android/iOS; phạm vi đã thống nhất là căn cứ trước code |
| 1 | Ghi baseline bản Rust | Có ảnh, video, dữ liệu hiệu năng và kết quả kiểm tra ban đầu |
| 2 | Tách Rust Core | Core chạy được không cần egui, xử lý được playback và queue |
| 3 | Tích hợp upstream | Các thay đổi được rà soát, có regression test và trạng thái từng mục |
| 4 | Thiết lập Flutter và FRB | Android và iOS build được, Flutter gọi Rust thật |
| 5 | Clean Architecture và Riverpod | Navigation, lifecycle, repository, event stream hoạt động |
| 6 | Design System | Theme, font, icon tự vẽ, glass, motion và responsive dùng chung |
| 7 | Dựng luồng hoàn chỉnh đầu tiên | Home → Play nguồn được phép → Mini player → Now Playing → Karaoke/Lyrics → Queue + media controls nền; một owner, motion và kiểm thử thật |
| 8 | Discovery và Search | Toàn bộ browse, tìm kiếm và màn chi tiết |
| 9 | Library và Downloads | Nội dung online, local, cache, offline, playlist |
| 10 | Player nâng cao | Karaoke riêng, Music/Video switch, MV fullscreen/PiP theo capability, DSP, audio settings, comments, related |
| 11 | Settings và Account | Đăng nhập, theme, icon, cài đặt và dữ liệu người dùng |
| 12 | Tính năng nâng cao | Jam, casting, Transfer, Recognize, Link, integrations |
| 13 | Hoàn thiện responsive và animation | Rà soát từng màn, popup, menu và thiết bị |
| 14 | Performance và regression | Đạt tiêu chí hiệu năng, tương thích và chức năng |
| 15 | Chuyển bản chính 1.1.0 | Kiểm thử nâng cấp trên Android/iOS, signing/ABI, đóng gói và giữ đường rollback; anh duyệt trước publish |

Responsive và animation được thực hiện ngay trong từng giai đoạn phát triển màn hình. Giai đoạn 13 là vòng kiểm tra tổng thể.

**Cuốn chiếu:** sau khi gửi bản kế hoạch, làm giai đoạn 0 kiểm kê + giai đoạn 1 baseline trước; báo danh mục/điều đã xác minh, vướng mắc và đề xuất thứ tự. Giai đoạn 2 phải chứng minh core headless thật với fixture hợp lệ, lệnh background chạy khi không có UI, save/shutdown/reopen và bridge contract trước khi mở rộng màn. Song song chỉ giao các việc có ownership rõ, không merge phần chưa review. Sau từng giai đoạn báo phần triển khai hoàn tất và riêng kết quả kiểm thử, chủ động bước tiếp nếu đạt gate trong phạm vi đã duyệt; không hỏi lại các quyết định có sẵn, không cài đè stable hoặc public khi chưa đủ bằng chứng.

Mỗi giai đoạn có thay đổi độc lập, có thể review và kiểm thử riêng. Những phần giao việc cho coding worker phải được kiểm tra diff và chạy lại các bước xác minh bằng chính môi trường dự án.

---

## 13. Kiểm thử và tiêu chí nghiệm thu

### 13.1. Ma trận kích thước

| Thiết bị mô phỏng | Kích thước logic tham chiếu |
|---|---|
| Điện thoại rất nhỏ | 320 × 568 |
| Android nhỏ | 360 × 640 |
| Điện thoại tiêu chuẩn | 390 × 844 |
| Điện thoại lớn | 430 × 932 |
| Điện thoại ngang | 844 × 390 |
| Tablet nhỏ | 600 × 960 |
| iPad mini | 744 × 1133 |
| Tablet tiêu chuẩn | 800 × 1280 |
| Tablet lớn | 1024 × 1366 |
| Tablet ngang | 1366 × 1024 |
| Split screen | Thay đổi liên tục từ 280 đến 1024 |
| Foldable | Màn ngoài, màn trong, vùng bản lề |

Kiểm tra bổ sung với:

- Text scale mặc định, 130%, 150%, 200% và mức trợ năng lớn nhất hệ điều hành.
- Tiếng Việt, tiếng Anh, ngôn ngữ có chuỗi dài và RTL.
- Tiêu đề bài hát rất dài.
- Album không có artwork.
- Playlist hàng nghìn bài.
- Bàn phím đang mở.
- Mạng chậm hoặc mất kết nối.
- Chuyển theme khi đang phát nhạc.

Áp dụng nguyên tắc [adaptive layout](https://docs.flutter.dev/ui/adaptive-responsive/general) và [hỗ trợ chữ lớn](https://docs.flutter.dev/ui/accessibility/ui-design-and-styling) của Flutter.

### 13.2. Mục tiêu hiệu năng

Đo trên thiết bị thật bằng profile và release build, đối chiếu với bản Rust trên cùng thiết bị và cùng dữ liệu.

| Chỉ số | Mục tiêu |
|---|---|
| Frame budget 60 Hz | 16,67 ms |
| Frame budget 120 Hz | 8,33 ms |
| Frame trễ trong thao tác phổ biến | Dưới 1% trên thiết bị tham chiếu |
| Animation khi cuộn | Không xuất hiện giật kéo dài |
| Chuyển bài | Không phát lại ngoài ý muốn hoặc mất trạng thái |
| Background playback | Hoạt động khi khóa màn hình |
| Bộ nhớ | Không tăng liên tục khi lặp lại luồng sử dụng |
| CPU khi idle | Không render liên tục khi không cần |
| Pin | Đo và so sánh với baseline Rust |
| Audio | Không phát sinh gián đoạn từ animation hoặc navigation |

Các con số trên là mục tiêu kỹ thuật cần đo, chưa phải kết quả benchmark đã đạt.

### 13.3. Các lớp kiểm thử

- Rust unit test và regression test.
- Rust Core integration test không phụ thuộc UI.
- Bridge contract test giữa Dart và Rust.
- Riverpod provider test bằng repository giả lập.
- Widget test cho layout và trạng thái.
- Golden test cho component, icon, theme và kích thước.
- Animation test tại 0/25/50/75/100%, exit/cancel/reverse, kèm frame diff/recording cho mọi transition có ý nghĩa; đo 60/120 Hz trên thiết bị thật, không chỉ hiệu ứng trong simulator.
- Integration test với Rust Core thật.
- Kiểm tra thủ công bằng video ở tốc độ thực và quay chậm.
- Kiểm thử thiết bị thật cho audio, Bluetooth, background, casting, Liquid Glass và hiệu năng.
- Kiểm thử nâng cấp từ bản Rust 1.0.3 mà không mất dữ liệu, ARMv7/ARM64, Android API26 và các phiên bản đang hỗ trợ, iOS/iPadOS 17+; PiP/native glass theo capability. Appium chỉ là công cụ E2E tùy chọn nếu môi trường/dung lượng cho phép và có phạm vi được phê duyệt; không phụ thuộc bắt buộc hay cài một loạt tooling chưa cần.
- Regression thực tế: Home/lock/background/Quick Settings/Control Center Next/Previous + cover đổi đúng, recents swipe Android dừng và mở lại đúng resume, swipe khi đang khởi tạo service, mất mạng/reconnect, slider seek, quyền mic và lỗi recognition, upgrade signer/ABI, playlist Radio/Reshuffle, modal/keyboard/overlay, Mini→Full texture/morph không flash. Test dữ liệu giả và media có quyền, ghi rõ nền tảng nào chưa test.

Playback được xác minh bằng tài liệu âm thanh được phép sử dụng. Việc tải được metadata không được tính là đã xác minh phát nhạc.

---

## 14. Quản lý tiến độ và định nghĩa hoàn thành

Tạo bộ tài liệu theo dõi migration trong repository:

| Tài liệu | Nội dung |
|---|---|
| `MIGRATION_PLAN.md` | Kiến trúc và lộ trình |
| `FEATURE_PARITY.md` | Từng chức năng và trạng thái hai nền tảng |
| `UPSTREAM_PARITY.md` | Commit upstream, thay đổi, quyết định và kiểm thử |
| `ICON_INVENTORY.md` | Danh mục icon cũ và icon tự vẽ mới |
| `MOTION_SPEC.md` | Animation hiện có và animation bổ sung |
| `RESPONSIVE_SPEC.md` | Bố cục, breakpoint và hành vi thích ứng |
| `BRIDGE_CONTRACT.md` | API Rust, DTO, events và ownership |
| `QA_REPORT.md` | Kết quả kiểm thử và bằng chứng thực tế |

Mỗi chức năng được đánh dấu riêng theo các mức:

- Chưa triển khai.
- Đang triển khai.
- Hoàn thành một phần.
- Đã triển khai.
- Đã qua kiểm thử tự động.
- Đã xác minh Android.
- Đã xác minh iOS.
- Bị chặn bởi thiết bị, tài khoản hoặc dịch vụ.
- Không áp dụng, kèm lý do.

### Điều kiện để chính thức thay thế bản Rust UI

- [ ] 100% màn hình và hành động thuộc phạm vi đã được chuyển.
- [ ] Mọi feature UI đã đọc/áp dụng `frontend-design` + `impeccable`, có screenshot/golden review thực tế và polish có gu, giữ Vyn identity và Liquid Glass trong suốt; không bố cục AI đại trà.
- [ ] 100% icon điều khiển do Vyn tự thiết kế.
- [ ] Không sử dụng thư viện icon bên thứ ba.
- [ ] Toàn bộ animation hiện tại được tái tạo; mọi height/width/layout meaningful, data enter/exit/crossfade, popup/sheet/menu, theme và gesture đảo chiều được đặc tả và nghiệm thu ngay theo từng feature.
- [ ] Motion có thời lượng nhìn thấy rõ, không jump/flash; Reduce Motion/accessibility, cancel và frame diffs/video thật 60/120 Hz có bằng chứng. Search không overlay đen, pull-refresh không toast/viền, network banner và cache/retry giữ đúng hành vi.
- [ ] Toàn bộ theme, font, artwork và tùy biến được bảo toàn theo quy định icon mới.
- [ ] Responsive đầy đủ từ điện thoại nhỏ đến tablet lớn.
- [ ] Không có lỗi overflow, chữ phóng to sai hoặc nút bị che.
- [ ] Rust Core hoạt động độc lập với Flutter UI; một playback owner và audio clock, shutdown/save/join có kiểm thử thật.
- [ ] Music/Video, MV PiP/fullscreen và Karaoke riêng hoạt động đúng capability + nguồn có quyền sử dụng; không phát trùng, không báo giả hỗ trợ.
- [ ] Tính năng mới và bug fix phù hợp từ hai upstream đã được xử lý.
- [ ] Dữ liệu cũ được khôi phục đúng.
- [ ] Playback, background audio và media controls được kiểm tra trên thiết bị thật.
- [ ] Android và iOS đạt tiêu chí nghiệm thu riêng.
- [ ] Có phương án rollback và backup về hành vi bản ổn định, giữ nguyên 1.0.3 cho đến khi 1.1.0 đạt QA và anh phê duyệt phát hành.

**Bản egui hiện tại được giữ làm bản tham chiếu trong suốt quá trình chuyển đổi.** Chỉ ngừng sử dụng làm giao diện chính sau khi Flutter đạt đầy đủ tiêu chí trên.

