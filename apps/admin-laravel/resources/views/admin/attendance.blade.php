@extends('layouts.admin')

@section('title', 'Presensi & Piket Driver')
@section('page_title', 'Presensi Harian & Jadwal Piket Driver')
@section('page_subtitle', 'Log sesi Ready/Off otomatis dari Radar Driver, rekap kedisiplinan bulanan, dan pengaturan jadwal piket')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.attendance') }}" class="form-row" style="align-items:end;margin-bottom:0;">
        <div>
            <label class="form-label">Bulan</label>
            <input type="month" name="month" class="input" value="{{ $month }}">
        </div>
        <div>
            <label class="form-label">Mitra Driver</label>
            <select name="driver_id">
                <option value="">Semua Driver</option>
                @foreach ($drivers as $d)
                    <option value="{{ $d->id }}" {{ $driverId === $d->id ? 'selected' : '' }}>
                        {{ $d->user->name ?? '-' }} ({{ $d->vehicle_plate }})
                    </option>
                @endforeach
            </select>
        </div>
        <div>
            <label class="form-label">Status Kehadiran</label>
            <select name="status">
                <option value="ALL" {{ $currentStatus === 'ALL' ? 'selected' : '' }}>Semua Status</option>
                @foreach (['HADIR', 'TERLAMBAT', 'IZIN', 'ALPHA'] as $st)
                    <option value="{{ $st }}" {{ $currentStatus === $st ? 'selected' : '' }}>{{ $st }}</option>
                @endforeach
            </select>
        </div>
        <div>
            <button type="submit" class="btn btn-primary">Terapkan Filter</button>
        </div>
    </form>
</div>

<div class="card" style="margin-bottom: 18px;">
    <div class="card-header">
        <h2 class="card-title">Rekap Kedisiplinan Bulanan ({{ $month }})</h2>
        <span class="muted">Dasar evaluasi kepatuhan piket &amp; durasi aktif bulanan</span>
    </div>
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Driver</th>
                <th>Plat</th>
                <th>Hadir</th>
                <th>Terlambat</th>
                <th>Izin</th>
                <th>Alpha</th>
                <th>Total Jam Aktif</th>
                <th>Kepatuhan</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($rekapByDriver as $r)
                <tr>
                    <td><strong>{{ $r['driver']->user->name ?? '-' }}</strong></td>
                    <td>{{ $r['driver']->vehicle_plate }}</td>
                    <td><span class="badge badge-success">{{ $r['hadir'] }}</span></td>
                    <td><span class="badge badge-warn">{{ $r['terlambat'] }}</span></td>
                    <td><span class="badge badge-info">{{ $r['izin'] }}</span></td>
                    <td><span class="badge badge-danger">{{ $r['alpha'] }}</span></td>
                    <td><strong>{{ $r['total_hours'] }} jam</strong></td>
                    <td>
                        <span class="badge {{ $r['compliance_pct'] >= 80 ? 'badge-success' : 'badge-warn' }}">
                            {{ $r['compliance_pct'] }}%
                        </span>
                    </td>
                </tr>
            @empty
                <tr><td colspan="8" class="muted">Belum ada data driver.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
</div>

<div class="grid grid-2" style="margin-bottom: 18px;">
    <div class="card">
        <h2 class="card-title" style="margin-bottom: 12px;">Catat / Koreksi Presensi Manual</h2>
        <form method="POST" action="{{ route('admin.attendance.store') }}">
            @csrf
            <div class="form-row">
                <div>
                    <label class="form-label">Driver</label>
                    <select name="driver_id" required>
                        @foreach ($drivers as $d)
                            <option value="{{ $d->id }}">{{ $d->user->name ?? '-' }} ({{ $d->vehicle_plate }})</option>
                        @endforeach
                    </select>
                </div>
                <div>
                    <label class="form-label">Tanggal</label>
                    <input type="date" name="attendance_date" class="input" value="{{ now()->toDateString() }}" required>
                </div>
            </div>
            <div class="form-row">
                <div>
                    <label class="form-label">Jam Ready (Online)</label>
                    <input type="time" name="online_time" class="input" value="08:00" required>
                </div>
                <div>
                    <label class="form-label">Jam Off (Offline)</label>
                    <input type="time" name="offline_time" class="input" value="17:00">
                </div>
                <div>
                    <label class="form-label">Status</label>
                    <select name="status" required>
                        <option value="HADIR">HADIR</option>
                        <option value="TERLAMBAT">TERLAMBAT</option>
                        <option value="IZIN">IZIN</option>
                        <option value="ALPHA">ALPHA</option>
                    </select>
                </div>
            </div>
            <div class="form-row">
                <div>
                    <label class="form-label">Alasan Pencatatan / Koreksi (Wajib Audit)</label>
                    <input type="text" name="reason" class="input" placeholder="Mis: Lupa toggle offline / Izin sakit konfirmasi WA" required>
                </div>
                <div>
                    <label class="form-label">Catatan Tambahan</label>
                    <input type="text" name="notes" class="input" placeholder="Opsional...">
                </div>
            </div>
            <button type="submit" class="btn btn-primary">Simpan Presensi</button>
        </form>
    </div>

    <div class="card">
        <h2 class="card-title" style="margin-bottom: 12px;">Atur Jadwal Piket Driver</h2>
        <form method="POST" action="{{ route('admin.attendance.schedules.store') }}">
            @csrf
            <div class="form-row">
                <div>
                    <label class="form-label">Driver</label>
                    <select name="driver_id" required>
                        @foreach ($drivers as $d)
                            <option value="{{ $d->id }}">{{ $d->user->name ?? '-' }} ({{ $d->vehicle_plate }})</option>
                        @endforeach
                    </select>
                </div>
                <div>
                    <label class="form-label">Hari Piket</label>
                    <select name="day_of_week" required>
                        @foreach ($dayNames as $num => $dayLabel)
                            <option value="{{ $num }}">{{ $dayLabel }}</option>
                        @endforeach
                    </select>
                </div>
            </div>
            <div class="form-row">
                <div>
                    <label class="form-label">Nama Shift</label>
                    <input type="text" name="shift_name" class="input" value="Piket Pagi-Sore" required>
                </div>
                <div>
                    <label class="form-label">Jam Mulai</label>
                    <input type="time" name="start_time" class="input" value="08:00" required>
                </div>
                <div>
                    <label class="form-label">Jam Selesai</label>
                    <input type="time" name="end_time" class="input" value="21:00" required>
                </div>
            </div>
            <button type="submit" class="btn btn-primary">Simpan Jadwal Piket</button>
        </form>
    </div>
</div>

<div class="card" style="margin-bottom: 18px;">
    <h2 class="card-title" style="margin-bottom: 12px;">Riwayat Presensi Harian (Jam Ready &amp; Jam Off)</h2>
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Tanggal</th>
                <th>Driver</th>
                <th>Jam Ready</th>
                <th>Jam Off</th>
                <th>Durasi</th>
                <th>Status</th>
                <th>Sumber / Catatan</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($logs as $log)
                <tr>
                    <td><strong>{{ $log->attendance_date?->format('Y-m-d') ?? $log->attendance_date }}</strong></td>
                    <td>{{ $log->driver->user->name ?? '-' }}<br><span class="muted">{{ $log->driver->vehicle_plate ?? '' }}</span></td>
                    <td>{{ $log->online_at?->format('H:i') ?? '-' }}</td>
                    <td>{{ $log->offline_at?->format('H:i') ?? 'Masih Online' }}</td>
                    <td>{{ $log->duration_minutes }} menit</td>
                    <td>
                        <span class="badge {{ $log->status === 'HADIR' ? 'badge-success' : ($log->status === 'TERLAMBAT' ? 'badge-warn' : 'badge-danger') }}">
                            {{ $log->status }}
                        </span>
                    </td>
                    <td>
                        <span class="muted">{{ $log->recorder ? 'Manual: ' . $log->recorder->name : 'Otomatis Radar App' }}</span>
                        @if ($log->notes)
                            <div style="font-size:12px;">{{ $log->notes }}</div>
                        @endif
                    </td>
                </tr>
            @empty
                <tr><td colspan="7" class="muted">Belum ada catatan presensi pada bulan ini.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
    <div style="margin-top:14px;">{{ $logs->links() }}</div>
</div>

<div class="card">
    <h2 class="card-title" style="margin-bottom: 12px;">Daftar Jadwal Piket Aktif</h2>
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Driver</th>
                <th>Hari</th>
                <th>Shift</th>
                <th>Jam Piket</th>
                <th>Status</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($schedules as $s)
                <tr>
                    <td><strong>{{ $s->driver->user->name ?? '-' }}</strong></td>
                    <td>{{ $dayNames[$s->day_of_week] ?? $s->day_of_week }}</td>
                    <td>{{ $s->shift_name }}</td>
                    <td>{{ $s->start_time }} – {{ $s->end_time }}</td>
                    <td><span class="badge {{ $s->is_active ? 'badge-success' : 'badge-danger' }}">{{ $s->is_active ? 'AKTIF' : 'NONAKTIF' }}</span></td>
                </tr>
            @empty
                <tr><td colspan="5" class="muted">Belum ada jadwal piket terdaftar.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
</div>
@endsection
