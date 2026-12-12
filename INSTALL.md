# Hướng dẫn cài đặt plugin Redmine Capacity & Gantt+

Plugin dành cho **Redmine 6.0**. Đã thử trên 6.0.13 (Ruby 3.3, SQLite). Chưa thử trên Redmine 5.x, MySQL hay PostgreSQL.

## 1. Chuẩn bị

- Redmine 6.0 đang chạy, có quyền quản trị (admin) và quyền chạy lệnh trên máy chủ.
- Máy chủ ra được internet để `bundle install` tải gem `caxlsx`.
- Sao lưu cơ sở dữ liệu trước khi cài.

## 2. Cài đặt

Đặt `<redmine>` là thư mục Redmine của bạn, ví dụ `/var/www/redmine`.

**Bước 1. Lấy mã nguồn**

```bash
git clone https://github.com/thiennt4444/redmine-add-in.git
```

**Bước 2. Chép plugin vào Redmine**

Plugin nằm trong thư mục con `plugin/redmine_capacity`. Tên thư mục đích phải là `redmine_capacity`.

```bash
cp -r redmine-add-in/plugin/redmine_capacity <redmine>/plugins/redmine_capacity
```

**Bước 3. Cài gem**

```bash
cd <redmine>
bundle install
```

**Bước 4. Tạo bảng trong cơ sở dữ liệu**

```bash
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
```

Lệnh này tạo hai bảng: `resource_allocations` và `user_capacities`.

**Bước 5. Biên dịch file JS và CSS**

```bash
bundle exec rake assets:precompile RAILS_ENV=production
```

Bắt buộc. Thiếu bước này thì trang Gantt+ không có JS và CSS.

**Bước 6. Khởi động lại Redmine**

Dùng cách bạn đang chạy Redmine, ví dụ:

```bash
sudo systemctl restart redmine       # systemd
touch <redmine>/tmp/restart.txt      # Passenger
docker restart <tên-container>       # Docker
```

**Bước 7. Kiểm tra**

Vào Administration → Plugins. Phải thấy **Redmine Capacity & Gantt**, bản **0.1.0**.

## 3. Thiết lập

1. **Bật module cho từng dự án**: Project → Settings → Modules → tick **Capacity**. Làm cả cho dự án con.
2. **Cấp quyền**: Administration → Roles and permissions, chọn vai trò, tick các quyền nhóm Capacity.

   | Quyền | Cho phép |
   |---|---|
   | `view_capacity` | Xem trang Capacity, bảng tải, xuất Excel |
   | `manage_capacity` | Thêm, sửa, xoá phân bổ; sửa giờ làm chuẩn |
   | `view_gantt_plus` | Xem tab Gantt+ |
   | `edit_gantt_plus` | Kéo thả đổi ngày (cần thêm quyền `edit_issues`) |

3. **Cài đặt plugin**: Administration → Plugins → Configure.
   - Giờ làm chuẩn mỗi tuần (mặc định 40).
   - Ngày nghỉ lễ, dạng `YYYY-MM-DD`, cách nhau bằng dấu phẩy.
   - Danh sách Bộ phận cho menu thả xuống (để trống thì dùng 4 bộ phận có sẵn).
   - Ánh xạ trạng thái Redmine sang trạng thái Excel.
4. **Ngày nghỉ cuối tuần**: Administration → Settings → Issue tracking → Non-working days.
5. **Nhóm DEV, BA, QC**: tạo các vai trò cùng tên (Administration → Roles) và gán cho thành viên dự án.
6. **Cột Phòng và Bộ phận trong Excel** (tuỳ chọn): tạo hai trường tuỳ chỉnh của người dùng tên `Phòng` và `Bộ phận`, rồi điền cho từng người.

Sau đó, mỗi dự án có thêm hai tab: **Capacity** và **Gantt+**. Cách dùng nằm trong `README.md`.

## 4. Cài bằng Docker

Cách nhanh, dùng image Redmine chính thức. Chép plugin vào container đang chạy rồi làm bước 3 đến 5 trong container:

```bash
docker cp redmine-add-in/plugin/redmine_capacity <container>:/usr/src/redmine/plugins/redmine_capacity
docker exec <container> sh -c "cd /usr/src/redmine && bundle install"
docker exec <container> sh -c "cd /usr/src/redmine && RAILS_ENV=production bundle exec rake redmine:plugins:migrate"
docker exec <container> sh -c "cd /usr/src/redmine && RAILS_ENV=production bundle exec rake assets:precompile"
docker restart <container>
```

Cách này mất plugin khi container bị tạo lại. Muốn giữ lâu, đưa plugin vào image:

```dockerfile
FROM redmine:6.0
COPY plugin/redmine_capacity /usr/src/redmine/plugins/redmine_capacity
RUN bundle install && RAILS_ENV=production bundle exec rake assets:precompile
```

Dockerfile này chưa được chạy đúng như viết. Các lệnh bên trong đã chạy được ở cách trên. Bảng dữ liệu vẫn cần chạy `redmine:plugins:migrate` sau khi container khởi động.

## 5. Nâng cấp

```bash
cd <redmine>
rm -r plugins/redmine_capacity
cp -r <thư-mục-mã-mới>/plugin/redmine_capacity plugins/redmine_capacity
bundle install
bundle exec rake redmine:plugins:migrate RAILS_ENV=production
bundle exec rake assets:precompile RAILS_ENV=production
# khởi động lại Redmine
```

Sửa JS hoặc CSS của plugin thì phải chạy lại `assets:precompile` và khởi động lại.

## 6. Gỡ plugin

Cảnh báo: bước này **xoá hết phân bổ và giờ làm chuẩn đã nhập**. Sao lưu trước.

```bash
cd <redmine>
bundle exec rake redmine:plugins:migrate NAME=redmine_capacity VERSION=0 RAILS_ENV=production
rm -r plugins/redmine_capacity
# khởi động lại Redmine
```

## 7. Gặp lỗi thì xem

| Triệu chứng | Nguyên nhân thường gặp | Cách sửa |
|---|---|---|
| Plugin không hiện trong Administration → Plugins | Sai tên thư mục, hoặc chưa khởi động lại | Thư mục phải là `plugins/redmine_capacity`; khởi động lại |
| Lỗi thiếu `caxlsx` | Chưa chạy `bundle install` | Chạy `bundle install` trong thư mục Redmine |
| Lỗi "table doesn't exist" | Chưa chạy migrate | Bước 4 |
| Gantt+ trống hoặc không có màu, lỗi 404 ở file `/assets/plugin_assets/...` | Chưa biên dịch file tĩnh | Bước 5, rồi khởi động lại |
| Không thấy tab Capacity hoặc Gantt+ | Dự án chưa bật module, hoặc vai trò chưa có quyền | Mục 3, bước 1 và 2 |
| Không kéo thả được một task | Thiếu `edit_gantt_plus` hoặc `edit_issues`, dự án của task chưa bật module, hoặc task cha lấy ngày từ task con | Kiểm tra từng điều kiện |
| Kéo thả báo "Có người khác vừa sửa" | Task vừa bị người khác đổi | Biểu đồ đã tải lại, kéo lại |
| Không thấy bảng "Team load by week" | Thiếu quyền `view_capacity` | Cấp quyền cho vai trò |
| Sheet Excel thiếu Phòng và Bộ phận | Chưa tạo trường tuỳ chỉnh của người dùng | Mục 3, bước 6 |
