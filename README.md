# Redmine Capacity & Gantt+

Plugin cho Redmine 6.0, thêm hai thứ Redmine chưa có:

1. **Năng lực nhân sự (Capacity)**: phân bổ % theo tuần cho từng người, tính tải theo tuần, xuất file Excel.
2. **Gantt+**: biểu đồ Gantt kéo thả được, kèm bảng tải nhân sự theo vai trò.

Đã chạy thử trên Redmine 6.0.13 (Ruby 3.3, SQLite). Chưa thử trên Redmine 5.x hoặc MySQL/PostgreSQL.

## 1. Cài đặt

Hướng dẫn đầy đủ từng bước, kèm Docker, nâng cấp, gỡ và xử lý lỗi: xem [INSTALL.md](INSTALL.md). Tóm tắt:

Trên máy chủ Redmine, trong thư mục Redmine:

```bash
cp -r plugin/redmine_capacity  <redmine>/plugins/redmine_capacity
cd <redmine>
bundle install                                              # cài gem caxlsx (xuất Excel)
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
bundle exec rake assets:precompile RAILS_ENV=production     # bắt buộc, nếu không Gantt+ không có JS/CSS
# khởi động lại Redmine (puma/passenger...)
```

Gỡ plugin:

```bash
bundle exec rake redmine:plugins:migrate NAME=redmine_capacity VERSION=0 RAILS_ENV=production
rm -r plugins/redmine_capacity
```

Sau khi sửa JS/CSS của plugin, chạy lại `assets:precompile` rồi khởi động lại.

## 2. Thiết lập sau khi cài

1. **Bật module cho từng dự án** (kể cả dự án con): Project → Settings → Modules → tick **Capacity**.
2. **Cấp quyền cho vai trò** (Administration → Roles and permissions, nhóm Capacity):

   | Quyền | Cho phép |
   |---|---|
   | `view_capacity` | Xem trang Capacity, bảng tải nhân sự, xuất Excel |
   | `manage_capacity` | Thêm, sửa, xoá phân bổ; sửa giờ làm chuẩn |
   | `view_gantt_plus` | Xem tab Gantt+ |
   | `edit_gantt_plus` | Kéo thả đổi ngày trong Gantt+ (cần thêm quyền `edit_issues`) |

3. **Cài đặt plugin** (Administration → Plugins → Redmine Capacity & Gantt → Configure):
   - **Giờ làm chuẩn mỗi tuần**: mặc định 40. Từng người có thể sửa riêng ở trang Capacity.
   - **Ngày nghỉ lễ**: dạng `YYYY-MM-DD`, cách nhau bằng dấu phẩy.
   - **Bộ phận (menu thả xuống)**: mỗi dòng một bộ phận. Để trống thì dùng 4 bộ phận trong file mẫu.
   - **Ánh xạ trạng thái**: mỗi dòng `Trạng thái Redmine = Trạng thái Excel`. Dùng cho sheet Projects.
4. **Ngày làm việc** lấy từ Administration → Settings → Issue tracking → Non-working days.
5. **Cột Phòng và Bộ phận trong Excel** (tuỳ chọn): tạo hai **trường tuỳ chỉnh của người dùng** tên `Phòng` và `Bộ phận`, rồi điền cho từng người. Chưa có thì hai cột để trống.
6. **Nhóm DEV / BA / QC**: tạo các vai trò cùng tên và gán cho thành viên dự án. Bảng tải nhóm theo vai trò Redmine.

## 3. Cách dùng

### Phân bổ và giờ chuẩn (tab Capacity)

- **Phân bổ nhân sự**: người, từ ngày, đến ngày, %. Gắn thêm một task hoặc để trống (cả dự án).
- **Giờ làm việc chuẩn mỗi tuần**: sửa cho từng thành viên ở đầu trang Capacity.
- Người phải là thành viên dự án. % từ 1 đến 100. Ngày kết thúc không trước ngày bắt đầu.

### Cách tính tải theo tuần

| Nguồn | Cách tính |
|---|---|
| Phân bổ nhập tay | `% × số ngày làm việc trùng tuần ÷ số ngày làm việc của tuần` |
| Task (không có phân bổ) | Task mở, có người nhận, có ngày bắt đầu, ngày hạn và giờ ước tính. Giờ còn lại = `ước tính × (100 − % hoàn thành)`, chia đều cho ngày làm việc từ hôm nay (hoặc ngày bắt đầu nếu muộn hơn) đến ngày hạn. Tải = giờ trong tuần ÷ giờ chuẩn × 100 |

Quy tắc ưu tiên:

- Phân bổ gắn với một task thay thế tải của đúng task đó.
- Phân bổ cả dự án thay thế tải từ task của người đó trong dự án đó, ở những tuần phân bổ phủ tới.
- Task quá hạn: toàn bộ giờ còn lại tính vào tuần hiện tại.
- Ngày nghỉ cuối tuần và ngày lễ không tính.

Trang Capacity có bảng người × 4 tuần. Từ 80 đến 100% màu vàng, trên 100% màu đỏ.

### Xuất Excel

Nút **Xuất Excel** ở trang Capacity (có ô chọn vai trò) và ở bảng tải trên Gantt+. Đường dẫn:

```
/projects/<dự-án>/capacity/export.xlsx?from=2026-01-05&weeks=15&group=issue&role=DEV
```

| Tham số | Ý nghĩa | Mặc định |
|---|---|---|
| `from` | Ngày bắt đầu (lấy về thứ Hai của tuần đó) | hôm nay |
| `weeks` | Số tuần, 1 đến 52 | 15 |
| `group=issue` | Mỗi task một dòng | mỗi dự án một dòng |
| `role` | Chỉ lấy một vai trò | tất cả |

File có 4 sheet theo file mẫu:

| Sheet | Nội dung |
|---|---|
| `Danh mục` | Danh sách Bộ phận, Trạng thái, Tiến độ cho menu thả xuống |
| `Capacity` | Họ tên, Vai trò, Phòng, Bộ phận, ID, Tên hạng mục, % theo tuần. Hàng 6 là `SUBTOTAL` (lọc theo tên thì tổng đổi theo, đỏ khi trên 100%). Cột Bộ phận có menu thả xuống |
| `Projects` | Mỗi hạng mục một dòng: Owner, Tiến độ, trạng thái từng tuần |
| `Team load` | Tải theo tuần, nhóm theo vai trò, có trung bình nhóm |

**Tiến độ** do plugin suy ra: có task mở quá hạn thì "Trễ tiến độ". Còn lại so % hoàn thành thực với % thời gian đã trôi. Hơn 20 điểm thì "Sớm tiến độ", kém hơn 20 điểm thì "Nguy cơ", còn lại "Đúng tiến độ".

**Trạng thái theo tuần** lấy từ lịch sử đổi trạng thái của task, đổi sang trạng thái Excel theo bảng ánh xạ. Mặc định: New → Mới tiếp nhận, Feedback → Phân tích, In Progress → Lập trình, Resolved → UAT, Closed → Hoàn thành, Rejected → Tạm dừng. Trạng thái khác: đóng thì "Hoàn thành", mở thì "Lập trình". Tuần chưa tới để trống.

### Gantt+ (tab Gantt+)

- **Cột task bên trái** và biểu đồ bên phải. Chọn Ngày, Tuần, Tháng hoặc Năm; nút Today.
- **Mũi tên phụ thuộc** lấy từ quan hệ "precedes" của Redmine.
- **Màu**: xanh (đang mở), đỏ (quá hạn), xám (đã đóng). Phần đậm là % hoàn thành.
- **Nhóm theo dự án**: có dòng tóm tắt cho từng dự án khi có dự án con. Bấm vào để thu gọn hoặc mở.
- **Kéo thả**: kéo thanh để dời, kéo mép để đổi ngày bắt đầu hoặc ngày hạn. Redmine lưu như sửa trong form: có lịch sử thay đổi, tự dời các task đi sau theo quan hệ, rồi biểu đồ tải lại.
  - Task kéo được khi người dùng có quyền `edit_gantt_plus` và `edit_issues`, dự án bật module Capacity, và luồng công việc cho phép sửa cả hai ngày.
  - Task cha lấy ngày từ task con thì không kéo được.
- **Xung đột**: nếu người khác vừa sửa task, lần kéo bị từ chối, biểu đồ tải lại và bạn kéo lại.
- **Bảng "Team load by week"** dưới biểu đồ: chọn ngày bắt đầu, số tuần (8, 12, 20, 26) và vai trò. Dòng nhóm đậm có tải trung bình. Rê chuột vào ô để xem tải theo dự án. Chỉ người có `view_capacity` mới thấy.

## 4. Giới hạn đã biết

- Gantt+ hiện tối đa 1000 task. Biểu đồ không tự làm mới.
- Chưa có ngày nghỉ phép riêng từng người.
- Sheet `Ho tro Projects` và công thức tự điền của file mẫu chưa có. Cột Owner và Ghi chú chưa nối với dữ liệu nhập tay.
- Cột bên trái của Gantt+ rộng cố định 470 px.
- Người giữ nhiều vai trò hiện ở từng nhóm trong bảng tải. Tải của họ là tổng thật.
- Vai trò tính theo từng dự án. Lọc Excel theo vai trò chỉ lấy dòng của dự án mà người đó có vai trò đó.
- Gantt+ dùng thư viện [Frappe Gantt](https://github.com/frappe/gantt) 1.2.2 (MIT), đã chép sẵn trong `assets/`. Giấy phép nằm ở `plugin/redmine_capacity/vendor_licenses/`.

## 5. Phát triển

Cần Docker. Máy chủ dev chạy ở http://127.0.0.1:3000 (`admin` / `admin`).

```bash
make build    # dựng image Redmine 6.0 kèm công cụ build
make up       # chạy container (plugin được mount vào)
make test     # chạy toàn bộ test của plugin (tạo lại DB test mỗi lần)
make assets   # biên dịch lại JS/CSS rồi khởi động lại (sau khi sửa assets)
make logs
make down
```

Thư mục `plugin/redmine_capacity/`:

| Đường dẫn | Việc |
|---|---|
| `lib/redmine_capacity/weekly_calculator.rb` | Tính tải theo tuần |
| `lib/redmine_capacity/xlsx_exporter.rb` | Dựng file Excel |
| `lib/redmine_capacity/item_status.rb` | Trạng thái và tiến độ theo hạng mục |
| `lib/redmine_capacity/gantt_data.rb` | Dữ liệu JSON cho Gantt+ |
| `lib/redmine_capacity/load_heatmap.rb` | Bảng tải theo người và vai trò |
| `app/controllers/` | `capacity`, `capacity_allocations`, `gantt_plus` |
| `assets/` | JS và CSS của Gantt+ |
