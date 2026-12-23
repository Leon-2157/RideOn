<?php

namespace App\Http\Controllers;

use App\Models\AuditLog;
use App\Models\Driver;
use App\Models\DriverAttendanceLog;
use App\Models\DriverSchedule;
use App\Models\Order;
use App\Models\SupportTicket;
use App\Models\Wallet;
use App\Models\WalletTransaction;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class OwnerAndGovernanceController extends Controller
{
    public const DAY_NAMES = [
        1 => 'Senin',
        2 => 'Selasa',
        3 => 'Rabu',
        4 => 'Kamis',
        5 => 'Jumat',
        6 => 'Sabtu',
        7 => 'Minggu',
    ];

    public static function writeAudit(
        string $action,
        string $entityType,
        string $entityId,
        ?array $before = null,
        ?array $after = null,
        ?string $reason = null,
        ?string $evidenceUrl = null
    ): void {
        $user = Auth::user();
        AuditLog::create([
            'id' => (string) Str::uuid(),
            'actor_user_id' => $user?->id,
            'actor_role' => strtoupper((string) ($user?->role ?? 'SYSTEM')),
            'actor_name' => (string) ($user?->name ?? 'System'),
            'action' => $action,
            'entity_type' => $entityType,
            'entity_id' => $entityId,
            'before_json' => $before !== null ? json_encode($before, JSON_UNESCAPED_UNICODE) : null,
            'after_json' => $after !== null ? json_encode($after, JSON_UNESCAPED_UNICODE) : null,
            'reason' => $reason,
            'evidence_url' => $evidenceUrl,
            'created_at' => now(),
        ]);
    }

    public function attendance(Request $request)
    {
        $month = (string) $request->query('month', now()->format('Y-m'));
        if (!preg_match('/^\d{4}-\d{2}$/', $month)) {
            $month = now()->format('Y-m');
        }
        $start = Carbon::createFromFormat('Y-m', $month)->startOfMonth();
        $end = $start->copy()->endOfMonth();

        $driverId = trim((string) $request->query('driver_id', ''));
        $status = strtoupper(trim((string) $request->query('status', 'ALL')));

        $logsQuery = DriverAttendanceLog::with(['driver.user', 'recorder'])
            ->whereBetween('attendance_date', [$start->toDateString(), $end->toDateString()])
            ->orderByDesc('attendance_date')
            ->orderByDesc('online_at');

        if ($driverId !== '') {
            $logsQuery->where('driver_id', $driverId);
        }
        if (in_array($status, ['HADIR', 'TERLAMBAT', 'IZIN', 'ALPHA'], true)) {
            $logsQuery->where('status', $status);
        }

        $logs = $logsQuery->paginate(20)->withQueryString();
        $drivers = Driver::with('user')->orderBy('created_at')->get();

        $allMonthLogs = DriverAttendanceLog::whereBetween('attendance_date', [$start->toDateString(), $end->toDateString()])->get();
        $rekapByDriver = $drivers->map(function (Driver $d) use ($allMonthLogs) {
            $dLogs = $allMonthLogs->where('driver_id', $d->id);
            $hadir = $dLogs->where('status', 'HADIR')->count();
            $terlambat = $dLogs->where('status', 'TERLAMBAT')->count();
            $izin = $dLogs->where('status', 'IZIN')->count();
            $alpha = $dLogs->where('status', 'ALPHA')->count();
            $minutes = (int) $dLogs->sum('duration_minutes');
            $totalDays = $hadir + $terlambat + $izin + $alpha;
            $compliance = $totalDays > 0 ? round((($hadir + $terlambat) / $totalDays) * 100, 1) : 0.0;

            return [
                'driver' => $d,
                'hadir' => $hadir,
                'terlambat' => $terlambat,
                'izin' => $izin,
                'alpha' => $alpha,
                'total_hours' => round($minutes / 60, 1),
                'compliance_pct' => $compliance,
            ];
        });

        $schedules = DriverSchedule::with('driver.user')
            ->orderBy('driver_id')
            ->orderBy('day_of_week')
            ->get();

        return view('admin.attendance', [
            'month' => $month,
            'driverId' => $driverId,
            'currentStatus' => $status,
            'logs' => $logs,
            'drivers' => $drivers,
            'rekapByDriver' => $rekapByDriver,
            'schedules' => $schedules,
            'dayNames' => self::DAY_NAMES,
        ]);
    }

    public function storeAttendance(Request $request)
    {
        $data = $request->validate([
            'driver_id' => ['required', 'string', 'exists:drivers,id'],
            'attendance_date' => ['required', 'date'],
            'online_time' => ['required', 'date_format:H:i'],
            'offline_time' => ['nullable', 'date_format:H:i'],
            'status' => ['required', 'in:HADIR,TERLAMBAT,IZIN,ALPHA'],
            'notes' => ['nullable', 'string', 'max:255'],
            'reason' => ['required', 'string', 'max:500'],
        ]);

        $onlineAt = Carbon::parse($data['attendance_date'] . ' ' . $data['online_time']);
        $offlineAt = null;
        $durationMinutes = 0;
        if (!empty($data['offline_time'])) {
            $offlineAt = Carbon::parse($data['attendance_date'] . ' ' . $data['offline_time']);
            if ($offlineAt->greaterThan($onlineAt)) {
                $durationMinutes = (int) $onlineAt->diffInMinutes($offlineAt);
            }
        }

        $log = DriverAttendanceLog::create([
            'id' => (string) Str::uuid(),
            'driver_id' => $data['driver_id'],
            'attendance_date' => $data['attendance_date'],
            'online_at' => $onlineAt,
            'offline_at' => $offlineAt,
            'duration_minutes' => $durationMinutes,
            'status' => $data['status'],
            'notes' => trim((string) ($data['notes'] ?? '')),
            'recorded_by' => Auth::id(),
        ]);

        self::writeAudit(
            'ATTENDANCE_RECORDED',
            'driver_attendance_logs',
            $log->id,
            null,
            [
                'driver_id' => $log->driver_id,
                'attendance_date' => $data['attendance_date'],
                'status' => $log->status,
                'duration_minutes' => $durationMinutes,
            ],
            trim($data['reason'])
        );

        return redirect()->route('admin.attendance', ['month' => substr($data['attendance_date'], 0, 7)])
            ->with('status', 'Catatan presensi driver berhasil disimpan dan direkam ke Audit Log.');
    }

    public function storeSchedule(Request $request)
    {
        $data = $request->validate([
            'driver_id' => ['required', 'string', 'exists:drivers,id'],
            'day_of_week' => ['required', 'integer', 'min:1', 'max:7'],
            'shift_name' => ['required', 'string', 'max:64'],
            'start_time' => ['required', 'date_format:H:i'],
            'end_time' => ['required', 'date_format:H:i'],
            'is_active' => ['nullable', 'boolean'],
        ]);

        $existing = DriverSchedule::where('driver_id', $data['driver_id'])
            ->where('day_of_week', (int) $data['day_of_week'])
            ->first();
        $before = $existing ? $existing->only(['shift_name', 'start_time', 'end_time', 'is_active']) : null;

        $schedule = DriverSchedule::updateOrCreate(
            [
                'driver_id' => $data['driver_id'],
                'day_of_week' => (int) $data['day_of_week'],
            ],
            [
                'id' => $existing?->id ?: (string) Str::uuid(),
                'shift_name' => trim($data['shift_name']),
                'start_time' => $data['start_time'],
                'end_time' => $data['end_time'],
                'is_active' => (bool) ($data['is_active'] ?? true),
            ]
        );

        self::writeAudit(
            'UPDATE_DRIVER_SCHEDULE',
            'driver_schedules',
            $schedule->id,
            $before,
            $schedule->only(['driver_id', 'day_of_week', 'shift_name', 'start_time', 'end_time', 'is_active']),
            'Pembaruan jadwal piket driver'
        );

        return redirect()->route('admin.attendance')->with('status', 'Jadwal piket driver berhasil disimpan.');
    }

    private function resolvePeriodRange(Request $request): array
    {
        $period = strtolower((string) $request->query('period', 'monthly'));
        if (!in_array($period, ['daily', 'monthly', 'custom'], true)) {
            $period = 'monthly';
        }

        if ($period === 'daily') {
            $day = (string) $request->query('start_date', now()->toDateString());
            $start = Carbon::parse($day)->startOfDay();
            $end = $start->copy()->endOfDay();
        } elseif ($period === 'custom' && $request->filled('start_date') && $request->filled('end_date')) {
            $start = Carbon::parse((string) $request->query('start_date'))->startOfDay();
            $end = Carbon::parse((string) $request->query('end_date'))->endOfDay();
            if ($end->lessThan($start)) {
                $end = $start->copy()->endOfDay();
            }
        } else {
            $month = (string) $request->query('month', now()->format('Y-m'));
            if (!preg_match('/^\d{4}-\d{2}$/', $month)) {
                $month = now()->format('Y-m');
            }
            $start = Carbon::createFromFormat('Y-m', $month)->startOfMonth();
            $end = $start->copy()->endOfMonth();
        }

        return [$period, $start, $end];
    }

    private function buildDriverReportRows(Carbon $start, Carbon $end, string $serviceType = 'ALL'): array
    {
        $ordersQuery = Order::whereBetween('created_at', [$start, $end]);
        if (in_array($serviceType, ['RIDE_MOTOR', 'RIDE_MOBIL', 'FLEX_FOOD', 'FLEX_SEND'], true)) {
            $ordersQuery->where('service_type', $serviceType);
        }
        $orders = $ordersQuery->get();

        $completedOrders = $orders->where('status', 'COMPLETED');
        $summary = [
            'total_orders' => $orders->count(),
            'completed_orders' => $completedOrders->count(),
            'cancelled_orders' => $orders->where('status', 'CANCELLED')->count(),
            'total_delivery_fee' => (int) $completedOrders->sum('delivery_fee'),
            'total_talangan' => (int) $completedOrders->sum('talangan_actual_amount'),
            'total_driver_commission' => (int) $completedOrders->sum('platform_commission_driver'),
            'total_store_commission' => (int) $completedOrders->sum('platform_commission_store'),
            'total_platform_revenue' => (int) $completedOrders->sum('platform_commission_driver')
                + (int) $completedOrders->sum('platform_commission_store'),
            'total_gmv' => (int) $completedOrders->sum('total_customer_pay'),
        ];

        $drivers = Driver::with('user')->orderBy('created_at')->get();
        $wallets = Wallet::where('owner_type', 'DRIVER')->pluck('balance', 'owner_id');
        $attendance = DriverAttendanceLog::whereBetween('attendance_date', [$start->toDateString(), $end->toDateString()])->get();

        $driverRows = $drivers->map(function (Driver $d) use ($completedOrders, $wallets, $attendance) {
            $dOrders = $completedOrders->where('driver_id', $d->id);
            $dAtt = $attendance->where('driver_id', $d->id);

            return [
                'driver_id' => $d->id,
                'name' => $d->user?->name ?? '-',
                'phone' => $d->user?->phone ?? '-',
                'plate' => $d->vehicle_plate,
                'vehicle_type' => $d->vehicle_type,
                'rating_avg' => (float) $d->rating_avg,
                'completed_orders' => $dOrders->count(),
                'total_delivery_fee' => (int) $dOrders->sum('delivery_fee'),
                'total_talangan' => (int) $dOrders->sum('talangan_actual_amount'),
                'total_commission' => (int) $dOrders->sum('platform_commission_driver'),
                'attendance_days' => $dAtt->whereIn('status', ['HADIR', 'TERLAMBAT'])->count(),
                'late_days' => $dAtt->where('status', 'TERLAMBAT')->count(),
                'active_hours' => round(((int) $dAtt->sum('duration_minutes')) / 60, 1),
                'wallet_balance' => (int) ($wallets[$d->id] ?? 0),
            ];
        })->sortByDesc('completed_orders')->values();

        $dailyTrend = $completedOrders
            ->groupBy(fn (Order $o) => Carbon::parse($o->created_at)->toDateString())
            ->map(function ($dayOrders, $date) {
                return [
                    'date' => $date,
                    'orders' => $dayOrders->count(),
                    'delivery_fee' => (int) $dayOrders->sum('delivery_fee'),
                    'commission' => (int) $dayOrders->sum('platform_commission_driver')
                        + (int) $dayOrders->sum('platform_commission_store'),
                    'gmv' => (int) $dayOrders->sum('total_customer_pay'),
                ];
            })
            ->sortKeysDesc()
            ->values();

        return [$summary, $driverRows, $dailyTrend];
    }

    public function reports(Request $request)
    {
        [$period, $start, $end] = $this->resolvePeriodRange($request);
        $serviceType = strtoupper(trim((string) $request->query('service', 'ALL')));
        [$summary, $driverRows, $dailyTrend] = $this->buildDriverReportRows($start, $end, $serviceType);

        return view('admin.reports', [
            'period' => $period,
            'month' => $start->format('Y-m'),
            'startDate' => $start->toDateString(),
            'endDate' => $end->toDateString(),
            'currentService' => $serviceType,
            'summary' => $summary,
            'driverRows' => $driverRows,
            'dailyTrend' => $dailyTrend,
        ]);
    }

    public function exportReportsCsv(Request $request)
    {
        [$period, $start, $end] = $this->resolvePeriodRange($request);
        $serviceType = strtoupper(trim((string) $request->query('service', 'ALL')));
        [, $driverRows] = $this->buildDriverReportRows($start, $end, $serviceType);

        $filename = sprintf('rekap-driver-%s-sd-%s.csv', $start->toDateString(), $end->toDateString());
        $lines = [
            'Nama Driver,No WA,Plat,Tipe,Order Selesai,Total Ongkir,Total Talangan,Potongan Komisi,Hari Hadir,Terlambat,Jam Aktif,Saldo Dompet',
        ];
        foreach ($driverRows as $row) {
            $lines[] = implode(',', [
                '"' . str_replace('"', '""', $row['name']) . '"',
                '"' . $row['phone'] . '"',
                '"' . $row['plate'] . '"',
                $row['vehicle_type'],
                $row['completed_orders'],
                $row['total_delivery_fee'],
                $row['total_talangan'],
                $row['total_commission'],
                $row['attendance_days'],
                $row['late_days'],
                $row['active_hours'],
                $row['wallet_balance'],
            ]);
        }

        return response(implode("\n", $lines), 200, [
            'Content-Type' => 'text/csv; charset=UTF-8',
            'Content-Disposition' => 'attachment; filename="' . $filename . '"',
        ]);
    }

    public function auditLogs(Request $request)
    {
        $action = strtoupper(trim((string) $request->query('action', 'ALL')));
        $entityType = trim((string) $request->query('entity_type', 'ALL'));
        $q = trim((string) $request->query('q', ''));

        $query = AuditLog::orderByDesc('created_at');
        if ($action !== '' && $action !== 'ALL') {
            $query->where('action', $action);
        }
        if ($entityType !== '' && $entityType !== 'ALL') {
            $query->where('entity_type', $entityType);
        }
        if ($q !== '') {
            $query->where(function ($sub) use ($q) {
                $sub->where('actor_name', 'like', "%{$q}%")
                    ->orWhere('reason', 'like', "%{$q}%")
                    ->orWhere('entity_id', 'like', "%{$q}%");
            });
        }

        $actions = AuditLog::select('action')->distinct()->orderBy('action')->pluck('action');
        $entities = AuditLog::select('entity_type')->distinct()->orderBy('entity_type')->pluck('entity_type');

        return view('admin.audit_logs', [
            'logs' => $query->paginate(25)->withQueryString(),
            'actions' => $actions,
            'entities' => $entities,
            'currentAction' => $action,
            'currentEntity' => $entityType,
            'searchQuery' => $q,
        ]);
    }

    public function ownerDashboard(Request $request)
    {
        $month = (string) $request->query('month', now()->format('Y-m'));
        if (!preg_match('/^\d{4}-\d{2}$/', $month)) {
            $month = now()->format('Y-m');
        }
        $start = Carbon::createFromFormat('Y-m', $month)->startOfMonth();
        $end = $start->copy()->endOfMonth();

        [$summary, $driverRows, $dailyTrend] = $this->buildDriverReportRows($start, $end);

        $openTicketsByCategory = SupportTicket::whereIn('status', ['OPEN', 'IN_PROGRESS'])
            ->select('category', DB::raw('COUNT(*) as total'))
            ->groupBy('category')
            ->pluck('total', 'category');

        $driverWallets = Wallet::where('owner_type', 'DRIVER')->get()->keyBy('owner_id');
        $drivers = Driver::with('user')->orderBy('created_at')->get();
        $recentAudits = AuditLog::orderByDesc('created_at')->limit(15)->get();

        return view('owner.dashboard', [
            'month' => $month,
            'summary' => $summary,
            'driverRows' => $driverRows,
            'dailyTrend' => $dailyTrend,
            'openTicketsByCategory' => $openTicketsByCategory,
            'drivers' => $drivers,
            'driverWallets' => $driverWallets,
            'recentAudits' => $recentAudits,
        ]);
    }

    public function ownerManualWalletAdjust(Request $request)
    {
        $data = $request->validate([
            'driver_id' => ['required', 'string', 'exists:drivers,id'],
            'amount' => ['required', 'integer', 'not_in:0'],
            'reason' => ['required', 'string', 'min:5', 'max:500'],
        ]);

        $ownerId = Auth::id();
        $driverId = $data['driver_id'];
        $amount = (int) $data['amount'];
        $reason = trim($data['reason']);

        $txId = null;
        $beforeBal = 0;
        $afterBal = 0;

        DB::transaction(function () use ($driverId, $amount, $reason, $ownerId, &$txId, &$beforeBal, &$afterBal) {
            $wallet = Wallet::firstOrCreate(
                ['owner_type' => 'DRIVER', 'owner_id' => $driverId],
                ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
            );
            $locked = Wallet::where('id', $wallet->id)->lockForUpdate()->firstOrFail();
            $beforeBal = (int) $locked->balance;
            $afterBal = $beforeBal + $amount;
            $locked->update(['balance' => $afterBal, 'updated_at' => now()]);

            $tx = WalletTransaction::create([
                'id' => (string) Str::uuid(),
                'wallet_id' => $locked->id,
                'tx_type' => 'MANUAL_ADJUST',
                'amount' => $amount,
                'balance_before' => $beforeBal,
                'balance_after' => $afterBal,
                'reference_type' => 'OWNER_ADJUSTMENT',
                'reference_id' => $ownerId,
                'description' => 'Penyesuaian Saldo Owner: ' . $reason,
                'actor_user_id' => $ownerId,
                'approved_by' => $ownerId,
                'created_at' => now(),
            ]);
            $txId = $tx->id;
        });

        self::writeAudit(
            'MANUAL_WALLET_ADJUST',
            'wallets',
            (string) $txId,
            ['driver_id' => $driverId, 'balance' => $beforeBal],
            ['driver_id' => $driverId, 'amount' => $amount, 'balance' => $afterBal],
            $reason
        );

        return redirect()->route('owner.dashboard')
            ->with('status', 'Penyesuaian saldo driver berhasil dieksekusi Owner & tercatat di Audit Log.');
    }
}
