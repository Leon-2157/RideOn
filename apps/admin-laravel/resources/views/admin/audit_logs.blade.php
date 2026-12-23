@extends('layouts.admin')

@section('title', 'Audit Log')
@section('page_title', 'Audit Log Perubahan & Koreksi Data')
@section('page_subtitle', 'Jejak audit tata kelola data: siapa mengubah apa, kapan, nilai sebelum/sesudah, dan alasan perubahan')

@section('content')
<div class="card" style="margin-bottom: 18px;">
    <form method="GET" action="{{ route('admin.audit_logs') }}" class="form-row" style="align-items:end;margin-bottom:0;">
        <div>
            <label class="form-label">Aksi</label>
            <select name="action">
                <option value="ALL">Semua Aksi</option>
                @foreach ($actions as $act)
                    <option value="{{ $act }}" {{ $currentAction === $act ? 'selected' : '' }}>{{ $act }}</option>
                @endforeach
            </select>
        </div>
        <div>
            <label class="form-label">Entitas</label>
            <select name="entity_type">
                <option value="ALL">Semua Entitas</option>
                @foreach ($entities as $ent)
                    <option value="{{ $ent }}" {{ $currentEntity === $ent ? 'selected' : '' }}>{{ $ent }}</option>
                @endforeach
            </select>
        </div>
        <div>
            <label class="form-label">Cari Pelaku / Alasan / ID</label>
            <input type="text" name="q" class="input" value="{{ $searchQuery }}" placeholder="Nama pelaku atau kata kunci alasan...">
        </div>
        <div>
            <button type="submit" class="btn btn-primary">Filter</button>
        </div>
    </form>
</div>

<div class="card">
    <div class="table-wrap">
        <table>
            <thead>
            <tr>
                <th>Waktu</th>
                <th>Pelaku &amp; Peran</th>
                <th>Aksi &amp; Entitas</th>
                <th>Alasan</th>
                <th>Sebelum → Sesudah</th>
            </tr>
            </thead>
            <tbody>
            @forelse ($logs as $log)
                <tr>
                    <td style="white-space:nowrap;">{{ $log->created_at?->format('Y-m-d H:i:s') ?? '-' }}</td>
                    <td>
                        <strong>{{ $log->actor_name }}</strong><br>
                        <span class="badge {{ $log->actor_role === 'OWNER' ? 'badge-purple' : 'badge-info' }}">{{ $log->actor_role }}</span>
                    </td>
                    <td>
                        <span class="badge badge-warn">{{ $log->action }}</span><br>
                        <span class="muted">{{ $log->entity_type }} · <code>{{ substr($log->entity_id, 0, 14) }}</code></span>
                    </td>
                    <td>{{ $log->reason ?? '-' }}</td>
                    <td style="max-width:360px;font-size:12px;">
                        @if ($log->before_json)
                            <div><strong>Before:</strong> <code>{{ $log->before_json }}</code></div>
                        @endif
                        @if ($log->after_json)
                            <div><strong>After:</strong> <code>{{ $log->after_json }}</code></div>
                        @endif
                    </td>
                </tr>
            @empty
                <tr><td colspan="5" class="muted">Belum ada catatan audit log.</td></tr>
            @endforelse
            </tbody>
        </table>
    </div>
    <div style="margin-top:16px;">{{ $logs->links() }}</div>
</div>
@endsection
