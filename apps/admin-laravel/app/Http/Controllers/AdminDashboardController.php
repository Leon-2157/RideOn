<?php

namespace App\Http\Controllers;

use App\Models\AiProvider;
use App\Models\Driver;
use App\Models\Mutasi;
use App\Models\Order;
use App\Models\PricingRule;
use App\Models\Promotion;
use App\Models\QrisTransaction;
use App\Models\Registration;
use App\Models\Store;
use App\Models\SupportTicket;
use App\Models\SystemSetting;
use App\Models\TalanganClaim;
use App\Models\User;
use App\Models\Wallet;
use App\Models\WalletTransaction;
use App\Models\Withdrawal;
use App\Services\QrisService;
use App\Services\RideOnBackendService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class AdminDashboardController extends Controller
{
    public function overview(RideOnBackendService $backend)
    {
        $metrics = [
            'total_orders' => Order::count(),
            'active_orders' => Order::whereNotIn('status', ['COMPLETED', 'CANCELLED'])->count(),
            'completed_orders' => Order::where('status', 'COMPLETED')->count(),
            'cancelled_orders' => Order::where('status', 'CANCELLED')->count(),
            'total_drivers' => Driver::count(),
            'online_drivers' => Driver::where('is_online', 1)
                ->whereHas('user', fn ($q) => $q->where('status', 'ACTIVE'))
                ->count(),
            'total_stores' => Store::count(),
            'open_stores' => Store::where('is_open', 1)
                ->whereHas('user', fn ($q) => $q->where('status', 'ACTIVE'))
                ->count(),
            'total_customers' => User::where('role', 'CUSTOMER')->count(),
            'pending_registrations' => Registration::where('status', 'PENDING')->count(),
            'pending_withdrawals' => Withdrawal::where('status', 'PENDING')->count(),
            'pending_talangan' => TalanganClaim::whereIn('status', ['SUBMITTED_STEP1', 'APPROVED_FOR_DONATION'])->count(),
            'open_tickets' => SupportTicket::whereIn('status', ['OPEN', 'IN_PROGRESS'])->count(),
            'gmv_completed' => (int) Order::where('status', 'COMPLETED')->sum('total_customer_pay'),
            'platform_revenue' => (int) Order::where('status', 'COMPLETED')
                ->selectRaw('COALESCE(SUM(platform_commission_driver + platform_commission_store), 0) as rev')
                ->value('rev'),
        ];

        $serviceBreakdown = Order::query()
            ->select('service_type', DB::raw('COUNT(*) as total'), DB::raw('COALESCE(SUM(total_customer_pay), 0) as volume'))
            ->groupBy('service_type')
            ->get()
            ->keyBy('service_type');

        $recentOrders = Order::with(['customer', 'driver.user', 'store'])
            ->orderByDesc('created_at')
            ->limit(10)
            ->get();

        $pendingRegistrations = Registration::with('user')
            ->where('status', 'PENDING')
            ->orderByDesc('created_at')
            ->limit(6)
            ->get();

        return view('admin.overview', [
            'metrics' => $metrics,
            'serviceBreakdown' => $serviceBreakdown,
            'recentOrders' => $recentOrders,
            'pendingRegistrations' => $pendingRegistrations,
            'aiSummary' => session('ai_executive_summary'),
        ]);
    }

    public function generateAiSummary(RideOnBackendService $backend)
    {
        $res = $backend->request('GET', '/ai/admin/executive-summary');
        if ($res && $res->successful() && !empty($res->json('summary'))) {
            $summary = (string) $res->json('summary');
        } else {
            $orders = Order::count();
            $completed = Order::where('status', 'COMPLETED')->count();
            $rev = number_format((int) Order::where('status', 'COMPLETED')
                ->selectRaw('COALESCE(SUM(platform_commission_driver + platform_commission_store), 0) as rev')
                ->value('rev'), 0, ',', '.');
            $drivers = Driver::where('is_online', 1)->count();
            $stores = Store::where('is_open', 1)->count();
            $pendingReg = Registration::where('status', 'PENDING')->count();
            $summary = "Ringkasan Eksekutif RideOn Lhokseumawe & Aceh Utara: Tercatat {$orders} total pesanan ({$completed} selesai) dengan akumulasi pendapatan komisi platform 5%:5% sebesar Rp {$rev}. Saat ini terdapat {$drivers} mitra driver online, {$stores} warung/toko buka, serta {$pendingReg} pendaftaran mitra menunggu verifikasi.";
        }

        return redirect()->route('admin.overview')->with('ai_executive_summary', $summary);
    }

    public function map()
    {
        $points = $this->collectMapPoints();

        return view('admin.map', [
            'points' => $points,
            'firebaseDbUrl' => config('services.firebase.database_url'),
            'firebaseProjectId' => config('services.firebase.project_id'),
            'firebaseApiKey' => config('services.firebase.api_key'),
            'firebaseAuthDomain' => config('services.firebase.auth_domain'),
        ]);
    }

    public function mapLocationsJson()
    {
        return response()->json([
            'points' => $this->collectMapPoints(),
            'timestamp' => now()->toIso8601String(),
        ]);
    }

    private function collectMapPoints(): array
    {
        $points = [];

        $activeOrders = Order::with('customer')
            ->whereNotIn('status', ['COMPLETED', 'CANCELLED'])
            ->latest('created_at')
            ->limit(50)
            ->get();

        $activeOrderByDriver = [];
        foreach ($activeOrders as $ao) {
            if (!empty($ao->driver_id) && !isset($activeOrderByDriver[$ao->driver_id])) {
                $activeOrderByDriver[$ao->driver_id] = $ao;
            }
        }

        $drivers = Driver::with('user')
            ->whereHas('user', fn ($q) => $q->where('status', 'ACTIVE'))
            ->get();

        foreach ($drivers as $d) {
            $activeOrder = $activeOrderByDriver[$d->id] ?? null;
            $hasValidCoords = $d->last_lat !== null && $d->last_lng !== null
                && (float) $d->last_lat != 0.0 && (float) $d->last_lng != 0.0;
            $points[] = [
                'id' => $d->id,
                'name' => $d->user?->name ?? 'Driver RideOn',
                'kind' => 'driver',
                'vehicle_type' => $d->vehicle_type,
                'vehicle_brand' => $d->vehicle_brand,
                'vehicle_color' => $d->vehicle_color,
                'vehicle_plate' => $d->vehicle_plate,
                'status' => $activeOrder
                    ? 'Sedang Mengantar'
                    : ($d->is_online ? 'Online / Standby' : 'Offline'),
                'is_online' => (bool) $d->is_online,
                'is_delivering' => $activeOrder !== null,
                'active_order_code' => $activeOrder?->order_code,
                'active_order_status' => $activeOrder?->status,
                'active_service_type' => $activeOrder?->service_type,
                'lat' => $hasValidCoords ? (float) $d->last_lat : null,
                'lng' => $hasValidCoords ? (float) $d->last_lng : null,
                'updated_at' => $d->location_updated_at
                    ? \Illuminate\Support\Carbon::parse($d->location_updated_at)->toIso8601String()
                    : null,
                'rating' => (float) $d->rating_avg,
            ];
        }

        $stores = Store::with('user')
            ->whereHas('user', fn ($q) => $q->where('status', 'ACTIVE'))
            ->get();

        foreach ($stores as $st) {
            $hasValidCoords = $st->lat !== null && $st->lng !== null
                && (float) $st->lat != 0.0 && (float) $st->lng != 0.0;
            $points[] = [
                'id' => $st->id,
                'name' => $st->store_name,
                'kind' => 'store',
                'category' => $st->category,
                'address' => $st->address,
                'open_time' => $st->open_time,
                'close_time' => $st->close_time,
                'status' => $st->is_open ? 'Buka' : 'Tutup',
                'is_open' => (bool) $st->is_open,
                'is_verified' => ($st->user?->status ?? '') === 'ACTIVE',
                'lat' => $hasValidCoords ? (float) $st->lat : null,
                'lng' => $hasValidCoords ? (float) $st->lng : null,
                'rating' => (float) $st->rating_avg,
            ];
        }

        foreach ($activeOrders->take(25) as $o) {
            $hasValidCoords = $o->pickup_lat !== null && $o->pickup_lng !== null
                && (float) $o->pickup_lat != 0.0 && (float) $o->pickup_lng != 0.0;
            $points[] = [
                'id' => $o->id,
                'name' => $o->order_code . ' (' . $o->service_type . ')',
                'order_code' => $o->order_code,
                'service_type' => $o->service_type,
                'customer_name' => $o->customer?->name,
                'kind' => 'order',
                'status' => $o->status,
                'lat' => $hasValidCoords ? (float) $o->pickup_lat : null,
                'lng' => $hasValidCoords ? (float) $o->pickup_lng : null,
                'address' => $o->pickup_address,
            ];
        }

        return $points;
    }

    public function registrations(Request $request, RideOnBackendService $backend)
    {
        $role = strtoupper((string) $request->query('role', 'ALL'));
        $status = strtoupper((string) $request->query('status', 'ALL'));

        $query = Registration::with(['user.driver', 'user.store'])->orderByDesc('created_at');
        if (in_array($role, ['CUSTOMER', 'DRIVER', 'STORE'], true)) {
            $query->where('applicant_role', $role);
        }
        if (in_array($status, ['PENDING', 'APPROVED', 'REJECTED'], true)) {
            $query->where('status', $status);
        }

        $counts = [
            'ALL' => Registration::count(),
            'PENDING' => Registration::where('status', 'PENDING')->count(),
            'CUSTOMER' => Registration::where('applicant_role', 'CUSTOMER')->count(),
            'DRIVER' => Registration::where('applicant_role', 'DRIVER')->count(),
            'STORE' => Registration::where('applicant_role', 'STORE')->count(),
        ];

        return view('admin.registrations', [
            'registrations' => $query->paginate(20)->withQueryString(),
            'currentRole' => $role,
            'currentStatus' => $status,
            'counts' => $counts,
            'backend' => $backend,
        ]);
    }

    public function decideRegistration(Request $request, string $id, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'action' => ['required', 'in:approve,reject'],
            'reason' => ['nullable', 'string', 'max:500'],
        ]);

        $reg = Registration::findOrFail($id);
        $action = $data['action'];
        $reason = trim((string) ($data['reason'] ?? 'Dokumen pendaftaran belum lengkap atau tidak sesuai.'));
        $adminId = Auth::id() ?: '00000000-0000-4000-8000-000000000001';

        $apiRes = $backend->request('POST', "/v1/admin/registrations/{$id}/{$action}", [
            'reason' => $reason,
        ]);

        if (!$apiRes || !$apiRes->successful()) {
            DB::transaction(function () use ($reg, $action, $reason, $adminId) {
                if ($action === 'approve') {
                    $reg->update([
                        'status' => 'APPROVED',
                        'reviewed_by' => $adminId,
                        'reviewed_at' => now(),
                        'rejection_reason' => null,
                    ]);
                    User::where('id', $reg->user_id)->update(['status' => 'ACTIVE']);
                    if ($reg->applicant_role === 'DRIVER') {
                        Driver::where('user_id', $reg->user_id)->update([
                            'approved_by' => $adminId,
                            'approved_at' => now(),
                            'is_online' => 1,
                        ]);
                        $driver = Driver::where('user_id', $reg->user_id)->first();
                        if ($driver) {
                            Wallet::firstOrCreate(
                                ['owner_type' => 'DRIVER', 'owner_id' => $driver->id],
                                ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
                            );
                        }
                    } elseif ($reg->applicant_role === 'STORE') {
                        Store::where('user_id', $reg->user_id)->update([
                            'approved_by' => $adminId,
                            'approved_at' => now(),
                            'is_open' => 1,
                        ]);
                        $store = Store::where('user_id', $reg->user_id)->first();
                        if ($store) {
                            Wallet::firstOrCreate(
                                ['owner_type' => 'STORE', 'owner_id' => $store->id],
                                ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
                            );
                        }
                    }
                } else {
                    $reg->update([
                        'status' => 'REJECTED',
                        'rejection_reason' => $reason !== '' ? $reason : 'Dokumen belum sesuai.',
                        'reviewed_by' => $adminId,
                        'reviewed_at' => now(),
                    ]);
                    User::where('id', $reg->user_id)->update(['status' => 'REJECTED']);
                }
            });
        }

        $msg = $action === 'approve'
            ? "Pendaftaran {$reg->applicant_role} berhasil disetujui."
            : "Pendaftaran {$reg->applicant_role} telah ditolak.";

        return back()->with('status', $msg);
    }

    public function orders(Request $request, RideOnBackendService $backend)
    {
        $service = strtoupper((string) $request->query('service', 'ALL'));
        $status = strtoupper((string) $request->query('status', 'ALL'));
        $q = trim((string) $request->query('q', ''));

        $query = Order::with(['customer', 'driver.user', 'store', 'items'])->orderByDesc('created_at');
        if (in_array($service, ['RIDE_MOTOR', 'RIDE_MOBIL', 'FLEX_FOOD', 'FLEX_SEND'], true)) {
            $query->where('service_type', $service);
        }
        if ($status !== 'ALL' && $status !== '') {
            $query->where('status', $status);
        }
        if ($q !== '') {
            $query->where(function ($sub) use ($q) {
                $sub->where('order_code', 'like', "%{$q}%")
                    ->orWhere('pickup_address', 'like', "%{$q}%")
                    ->orWhere('dropoff_address', 'like', "%{$q}%");
            });
        }

        return view('admin.orders', [
            'orders' => $query->paginate(20)->withQueryString(),
            'currentService' => $service,
            'currentStatus' => $status,
            'searchQuery' => $q,
            'backend' => $backend,
        ]);
    }

    public function drivers(Request $request)
    {
        $q = trim((string) $request->query('q', ''));
        $query = Driver::with('user')->orderByDesc('created_at');
        if ($q !== '') {
            $query->where(function ($sub) use ($q) {
                $sub->where('vehicle_plate', 'like', "%{$q}%")
                    ->orWhere('vehicle_brand', 'like', "%{$q}%")
                    ->orWhereHas('user', fn ($u) => $u->where('name', 'like', "%{$q}%")->orWhere('phone', 'like', "%{$q}%"));
            });
        }

        $drivers = $query->paginate(20)->withQueryString();
        $wallets = Wallet::where('owner_type', 'DRIVER')
            ->whereIn('owner_id', $drivers->pluck('id'))
            ->pluck('balance', 'owner_id');

        return view('admin.drivers', [
            'drivers' => $drivers,
            'wallets' => $wallets,
            'searchQuery' => $q,
        ]);
    }

    public function toggleDriverStatus(string $id, RideOnBackendService $backend)
    {
        $driver = Driver::with('user')->findOrFail($id);
        if ($driver->user) {
            $before = ['status' => $driver->user->status, 'is_online' => (bool) $driver->is_online];
            $next = $driver->user->status === 'SUSPENDED' ? 'ACTIVE' : 'SUSPENDED';
            $payload = ['status' => $next];
            if ($next === 'SUSPENDED') {
                $payload['is_online'] = false;
            }
            $remote = $backend->request('PATCH', "/v1/admin/drivers/{$id}", $payload);
            if (!$remote || !$remote->successful()) {
                $driver->user->update(['status' => $next]);
                if ($next === 'SUSPENDED') {
                    $driver->update(['is_online' => 0]);
                }
            }
            OwnerAndGovernanceController::writeAudit(
                'TOGGLE_DRIVER_STATUS',
                'drivers',
                $driver->id,
                $before,
                ['status' => $next, 'is_online' => (bool) $driver->fresh()->is_online],
                'Perubahan status akun mitra driver'
            );
        }

        return back()->with('status', 'Status akun driver berhasil diperbarui.');
    }

    public function stores(Request $request)
    {
        $q = trim((string) $request->query('q', ''));
        $query = Store::with(['user'])->withCount('menus')->orderByDesc('created_at');
        if ($q !== '') {
            $query->where(function ($sub) use ($q) {
                $sub->where('store_name', 'like', "%{$q}%")
                    ->orWhere('category', 'like', "%{$q}%")
                    ->orWhere('address', 'like', "%{$q}%");
            });
        }

        $stores = $query->paginate(20)->withQueryString();
        $wallets = Wallet::where('owner_type', 'STORE')
            ->whereIn('owner_id', $stores->pluck('id'))
            ->pluck('balance', 'owner_id');

        return view('admin.stores', [
            'stores' => $stores,
            'wallets' => $wallets,
            'searchQuery' => $q,
        ]);
    }

    public function toggleStoreStatus(string $id, RideOnBackendService $backend)
    {
        $store = Store::findOrFail($id);
        $nextOpen = !$store->is_open;
        $remote = $backend->request('PATCH', "/v1/admin/stores/{$id}", ['is_open' => $nextOpen]);
        if (!$remote || !$remote->successful()) {
            $store->update(['is_open' => $nextOpen]);
        }

        return back()->with('status', "Status operasional {$store->store_name} diperbarui.");
    }

    public function customers(Request $request)
    {
        $q = trim((string) $request->query('q', ''));
        $query = User::where('role', 'CUSTOMER')->orderByDesc('created_at');
        if ($q !== '') {
            $query->where(function ($sub) use ($q) {
                $sub->where('name', 'like', "%{$q}%")
                    ->orWhere('email', 'like', "%{$q}%")
                    ->orWhere('phone', 'like', "%{$q}%");
            });
        }

        $customers = $query->paginate(20)->withQueryString();
        $orderCounts = Order::whereIn('customer_id', $customers->pluck('id'))
            ->select('customer_id', DB::raw('COUNT(*) as cnt'))
            ->groupBy('customer_id')
            ->pluck('cnt', 'customer_id');

        return view('admin.customers', [
            'customers' => $customers,
            'orderCounts' => $orderCounts,
            'searchQuery' => $q,
        ]);
    }

    public function finance(Request $request, RideOnBackendService $backend)
    {
        $tab = $request->query('tab', 'qris');
        $staticQris = SystemSetting::where('key', 'payg_static_qris')->value('value') ?? '';
        $staticQrisMerchant = $staticQris !== '' ? (new QrisService())->getMerchantName($staticQris) : '';
        $paymentNotifyPhone = SystemSetting::where('key', 'payment_notify_phone')->value('value') ?? '';
        $hasMutasis = \Illuminate\Support\Facades\Schema::hasTable('mutasis');
        $mutasis = $hasMutasis ? Mutasi::with(['order', 'qrisTransaction'])->orderByDesc('created_at')->limit(60)->get() : collect([]);
        $pendingQris = QrisTransaction::where('status', 'PENDING')->orderByDesc('created_at')->get();

        return view('admin.finance', [
            'activeTab' => $tab,
            'staticQris' => $staticQris,
            'staticQrisMerchant' => $staticQrisMerchant,
            'paymentNotifyPhone' => $paymentNotifyPhone,
            'qrisTransactions' => QrisTransaction::with(['user', 'order'])->orderByDesc('created_at')->limit(50)->get(),
            'pendingQris' => $pendingQris,
            'mutasis' => $mutasis,
            'withdrawals' => Withdrawal::with(['requester', 'wallet'])->orderByDesc('created_at')->limit(50)->get(),
            'talanganClaims' => TalanganClaim::with(['order', 'driver.user'])->orderByDesc('created_at')->limit(50)->get(),
            'walletTransactions' => WalletTransaction::with('wallet')->orderByDesc('created_at')->limit(60)->get(),
            'backend' => $backend,
        ]);
    }

    public function saveQrisSetting(Request $request, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'payg_static_qris' => ['required', 'string', 'min:20'],
            'payment_notify_phone' => ['nullable', 'string', 'max:30'],
        ]);

        $qris = trim($data['payg_static_qris']);
        $notifyPhone = trim((string) ($data['payment_notify_phone'] ?? ''));

        $backend->request('PUT', '/v1/admin/settings', [
            'settings' => [
                'payg_static_qris' => $qris,
                'payment_notify_phone' => $notifyPhone,
            ],
        ]);
        $backend->request('POST', '/pay/admin/static-qris', [
            'static_qris' => $qris,
        ], ['X-PayG-Secret' => (string) config('services.rideon.payg_secret')]);

        SystemSetting::updateOrCreate(
            ['key' => 'payg_static_qris'],
            ['value' => $qris, 'updated_at' => now()]
        );
        SystemSetting::updateOrCreate(
            ['key' => 'payment_notify_phone'],
            ['value' => $notifyPhone, 'updated_at' => now()]
        );

        return redirect()->route('admin.finance', ['tab' => 'qris'])->with('status', 'String Static QRIS & nomor notifikasi pembayaran berhasil disimpan.');
    }

    public function confirmQris(string $referenceId, RideOnBackendService $backend)
    {
        $tx = QrisTransaction::where('reference_id', $referenceId)->firstOrFail();
        $apiRes = $backend->request('POST', "/pay/qris/{$referenceId}/confirm", [], [
            'X-PayG-Secret' => (string) config('services.rideon.payg_secret'),
        ]);

        if (!$apiRes || !$apiRes->successful()) {
            DB::transaction(function () use ($tx) {
                if ($tx->status === 'PAID') {
                    return;
                }
                $tx->update([
                    'status' => 'PAID',
                    'paid_at' => now(),
                    'verified_by' => Auth::id() ?: 'admin-manual',
                ]);
                if ($tx->purpose === 'ORDER_PAYMENT' && $tx->order_id) {
                    $order = Order::find($tx->order_id);
                    if ($order) {
                        $nextStatus = $order->status;
                        if ($order->status === 'CREATED') {
                            $nextStatus = $order->service_type === 'FLEX_FOOD'
                                ? 'WAITING_STORE_CONFIRM'
                                : 'SEARCHING_DRIVER';
                        }
                        $order->update([
                            'payment_status' => 'PAID',
                            'status' => $nextStatus,
                        ]);
                    }
                } elseif ($tx->purpose === 'DRIVER_TOPUP') {
                    $driver = Driver::where('user_id', $tx->user_id)->first();
                    if ($driver) {
                        $wallet = Wallet::firstOrCreate(
                            ['owner_type' => 'DRIVER', 'owner_id' => $driver->id],
                            ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
                        );
                        $before = (int) $wallet->balance;
                        $credit = (int) ($tx->base_amount ?: $tx->amount);
                        $after = $before + $credit;
                        $wallet->update(['balance' => $after, 'updated_at' => now()]);
                        WalletTransaction::create([
                            'id' => (string) Str::uuid(),
                            'wallet_id' => $wallet->id,
                            'tx_type' => 'TOPUP_QRIS',
                            'amount' => $credit,
                            'balance_before' => $before,
                            'balance_after' => $after,
                            'reference_type' => 'QRIS',
                            'reference_id' => $tx->reference_id,
                            'description' => 'Top-Up Saldo Driver via QRIS (Konfirmasi Admin)',
                            'actor_user_id' => Auth::id(),
                            'approved_by' => Auth::id(),
                            'created_at' => now(),
                        ]);
                    }
                } elseif ($tx->purpose === 'STORE_TOPUP') {
                    $store = Store::where('user_id', $tx->user_id)->first();
                    if ($store) {
                        $wallet = Wallet::firstOrCreate(
                            ['owner_type' => 'STORE', 'owner_id' => $store->id],
                            ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
                        );
                        $before = (int) $wallet->balance;
                        $credit = (int) ($tx->base_amount ?: $tx->amount);
                        $after = $before + $credit;
                        $wallet->update(['balance' => $after, 'updated_at' => now()]);
                        WalletTransaction::create([
                            'id' => (string) Str::uuid(),
                            'wallet_id' => $wallet->id,
                            'tx_type' => 'TOPUP_QRIS',
                            'amount' => $credit,
                            'balance_before' => $before,
                            'balance_after' => $after,
                            'reference_type' => 'QRIS',
                            'reference_id' => $tx->reference_id,
                            'description' => 'Top-Up Saldo Toko via QRIS (Konfirmasi Admin)',
                            'actor_user_id' => Auth::id(),
                            'approved_by' => Auth::id(),
                            'created_at' => now(),
                        ]);
                    }
                } elseif ($tx->purpose === 'CUSTOMER_TOPUP') {
                    $wallet = Wallet::firstOrCreate(
                        ['owner_type' => 'CUSTOMER', 'owner_id' => $tx->user_id],
                        ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
                    );
                    $before = (int) $wallet->balance;
                    $credit = (int) $tx->amount;
                    $after = $before + $credit;
                    $wallet->update(['balance' => $after, 'updated_at' => now()]);
                    WalletTransaction::create([
                        'id' => (string) Str::uuid(),
                        'wallet_id' => $wallet->id,
                        'tx_type' => 'TOPUP_QRIS',
                        'amount' => $credit,
                        'balance_before' => $before,
                        'balance_after' => $after,
                        'reference_type' => 'QRIS',
                        'reference_id' => $tx->reference_id,
                        'description' => 'Top-Up Saldo Dompet RideOn via QRIS (Konfirmasi Admin)',
                        'actor_user_id' => Auth::id(),
                        'approved_by' => Auth::id(),
                        'created_at' => now(),
                    ]);
                }
            });
        }

        return redirect()->route('admin.finance', ['tab' => 'qris'])->with('status', "Transaksi QRIS {$referenceId} ditandai PAID.");
    }

    public function decideWithdrawal(Request $request, string $id, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'action' => ['required', 'in:approve,reject'],
            'admin_notes' => ['nullable', 'string', 'max:500'],
            'transfer_proof_url' => ['nullable', 'string', 'max:512'],
        ]);

        $wd = Withdrawal::findOrFail($id);
        if ($wd->status !== 'PENDING') {
            return back()->withErrors(['withdrawal' => 'Penarikan ini sudah diproses sebelumnya.']);
        }

        $action = $data['action'];
        $notes = trim((string) ($data['admin_notes'] ?? ''));
        $proof = trim((string) ($data['transfer_proof_url'] ?? ''));
        $adminId = Auth::id() ?: '00000000-0000-4000-8000-000000000001';

        $apiRes = $backend->request('POST', "/v1/admin/withdrawals/{$id}/{$action}", [
            'admin_notes' => $notes,
            'transfer_proof_url' => $proof,
        ]);

        if (!$apiRes || !$apiRes->successful()) {
            DB::transaction(function () use ($wd, $action, $notes, $proof, $adminId) {
                $lockedWd = Withdrawal::where('id', $wd->id)->lockForUpdate()->first();
                if (!$lockedWd || $lockedWd->status !== 'PENDING') {
                    return;
                }
                if ($action === 'approve') {
                    $lockedWd->update([
                        'status' => 'APPROVED',
                        'transfer_proof_url' => $proof !== '' ? $proof : null,
                        'admin_notes' => $notes !== '' ? $notes : null,
                        'processed_by' => $adminId,
                        'processed_at' => now(),
                    ]);
                    $destLabel = trim(($lockedWd->bank_name ?? '') . ' (' . ($lockedWd->bank_account_number ?? '') . ')');
                    WalletTransaction::where('reference_type', 'WITHDRAWAL')
                        ->where('reference_id', $lockedWd->id)
                        ->where('amount', '<', 0)
                        ->update([
                            'description' => "Tarik Saldo Berhasil ke {$destLabel}",
                            'approved_by' => $adminId,
                        ]);
                } else {
                    $wallet = Wallet::where('id', $lockedWd->wallet_id)->lockForUpdate()->first();
                    if ($wallet) {
                        $before = (int) $wallet->balance;
                        $after = $before + (int) $lockedWd->amount;
                        $wallet->update(['balance' => $after, 'updated_at' => now()]);
                        WalletTransaction::create([
                            'id' => (string) Str::uuid(),
                            'wallet_id' => $wallet->id,
                            'tx_type' => 'MANUAL_ADJUST',
                            'amount' => (int) $lockedWd->amount,
                            'balance_before' => $before,
                            'balance_after' => $after,
                            'reference_type' => 'WITHDRAWAL',
                            'reference_id' => $lockedWd->id,
                            'description' => 'Pengembalian Saldo Penarikan Ditolak Admin',
                            'actor_user_id' => $adminId,
                            'approved_by' => $adminId,
                            'created_at' => now(),
                        ]);
                    }
                    $lockedWd->update([
                        'status' => 'REJECTED',
                        'admin_notes' => $notes !== '' ? $notes : 'Ditolak Admin',
                        'processed_by' => $adminId,
                        'processed_at' => now(),
                    ]);
                    $destLabel = trim(($lockedWd->bank_name ?? '') . ' (' . ($lockedWd->bank_account_number ?? '') . ')');
                    WalletTransaction::where('reference_type', 'WITHDRAWAL')
                        ->where('reference_id', $lockedWd->id)
                        ->where('amount', '<', 0)
                        ->update([
                            'description' => "Tarik Saldo Ditolak ke {$destLabel}",
                            'approved_by' => $adminId,
                        ]);
                }
            });
        }

        OwnerAndGovernanceController::writeAudit(
            $action === 'approve' ? 'APPROVE_WITHDRAWAL' : 'REJECT_WITHDRAWAL',
            'withdrawals',
            $wd->id,
            ['status' => 'PENDING', 'amount' => (int) $wd->amount],
            ['status' => $action === 'approve' ? 'APPROVED' : 'REJECTED'],
            $notes !== '' ? $notes : 'Keputusan penarikan saldo'
        );

        return redirect()->route('admin.finance', ['tab' => 'withdrawals'])
            ->with('status', $action === 'approve' ? 'Penarikan saldo disetujui.' : 'Penarikan ditolak & saldo dikembalikan ke dompet.');
    }

    public function decideTalangan(Request $request, string $id, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'action' => ['required', 'in:approve-step1,reimburse,reject'],
            'admin_notes' => ['nullable', 'string', 'max:500'],
        ]);

        $claim = TalanganClaim::findOrFail($id);
        $action = $data['action'];
        $notes = trim((string) ($data['admin_notes'] ?? ''));
        $adminId = Auth::id() ?: '00000000-0000-4000-8000-000000000001';

        $apiRes = $backend->request('POST', "/v1/admin/talangan-claims/{$id}/{$action}", [
            'admin_notes' => $notes,
        ]);

        if (!$apiRes || !$apiRes->successful()) {
            DB::transaction(function () use ($claim, $action, $notes, $adminId) {
                $locked = TalanganClaim::where('id', $claim->id)->lockForUpdate()->first();
                if (!$locked) {
                    return;
                }
                if ($action === 'approve-step1') {
                    $locked->update([
                        'status' => 'APPROVED_FOR_DONATION',
                        'admin_notes' => $notes !== '' ? $notes : null,
                        'reviewed_by' => $adminId,
                        'step1_approved_at' => now(),
                    ]);
                } elseif ($action === 'reimburse' && $locked->status !== 'COMPLETED_REIMBURSED') {
                    $wallet = Wallet::firstOrCreate(
                        ['owner_type' => 'DRIVER', 'owner_id' => $locked->driver_id],
                        ['id' => (string) Str::uuid(), 'balance' => 0, 'updated_at' => now()]
                    );
                    $before = (int) $wallet->balance;
                    $after = $before + (int) $locked->claimed_amount;
                    $wallet->update(['balance' => $after, 'updated_at' => now()]);
                    WalletTransaction::create([
                        'id' => (string) Str::uuid(),
                        'wallet_id' => $wallet->id,
                        'tx_type' => 'TALANGAN_REIMBURSE',
                        'amount' => (int) $locked->claimed_amount,
                        'balance_before' => $before,
                        'balance_after' => $after,
                        'reference_type' => 'TALANGAN_CLAIM',
                        'reference_id' => $locked->id,
                        'description' => 'Penggantian Klaim Talangan Donasi Panti Asuhan',
                        'actor_user_id' => $adminId,
                        'approved_by' => $adminId,
                        'created_at' => now(),
                    ]);
                    $locked->update([
                        'status' => 'COMPLETED_REIMBURSED',
                        'admin_notes' => $notes !== '' ? $notes : null,
                        'reviewed_by' => $adminId,
                        'reimbursed_at' => now(),
                    ]);
                } elseif ($action === 'reject') {
                    $locked->update([
                        'status' => 'REJECTED',
                        'admin_notes' => $notes !== '' ? $notes : 'Ditolak Admin',
                        'reviewed_by' => $adminId,
                    ]);
                }
            });
        }

        OwnerAndGovernanceController::writeAudit(
            'TALANGAN_' . strtoupper(str_replace('-', '_', $action)),
            'talangan_claims',
            $claim->id,
            ['status' => $claim->status],
            ['status' => $claim->fresh()?->status ?? $action],
            $notes !== '' ? $notes : 'Keputusan klaim talangan'
        );

        return redirect()->route('admin.finance', ['tab' => 'talangan'])
            ->with('status', 'Status klaim talangan berhasil diperbarui.');
    }

    public function settings(Request $request, RideOnBackendService $backend)
    {
        $tab = $request->query('tab', 'tariffs');

        $providers = AiProvider::orderBy('priority_order')->get()->map(function (AiProvider $p) use ($backend) {
            $p->masked_key = $backend->maskApiKey($p->api_key_encrypted);
            return $p;
        });

        $waSessionCount = DB::table('whatsapp_sessions')->count();
        $waStatus = [
            'connected' => $waSessionCount > 0,
            'qr' => null,
            'session_keys' => $waSessionCount,
            'sandbox' => false,
            'gateway_status' => null,
            'user' => null,
        ];
        $waRes = $backend->request('GET', '/wa/status', [], [
            'X-Gateway-Secret' => (string) config('services.rideon.wa_secret'),
        ]);
        if ($waRes && $waRes->successful()) {
            $gatewayStatus = $waRes->json('status');
            $paired = $waRes->json('paired');
            $connected = $waRes->json('connected');
            $waStatus['connected'] = $paired !== null
                ? (bool) $paired
                : ($connected !== null ? (bool) $connected : ($gatewayStatus === 'connected'));
            $waStatus['qr'] = $waRes->json('qr') ?? $waRes->json('qr_data_url') ?? null;
            $waStatus['sandbox'] = (bool) ($waRes->json('sandbox') ?? false);
            $waStatus['gateway_status'] = is_string($gatewayStatus) ? $gatewayStatus : null;
            $waStatus['user'] = is_array($waRes->json('user')) ? $waRes->json('user') : null;
        }

        $ticketCategory = strtoupper(trim((string) $request->query('ticket_category', 'ALL')));
        $ticketsQuery = SupportTicket::with(['driver.user', 'order'])->orderByDesc('created_at');
        if (in_array($ticketCategory, ['KETERLAMBATAN', 'BARANG_TIDAK_SESUAI', 'SELISIH_BIAYA', 'LAYANAN_KURIR', 'AKUN_APLIKASI', 'LAINNYA'], true)) {
            $ticketsQuery->where('category', $ticketCategory);
        }

        $promotions = Promotion::orderByDesc('created_at')->get()->map(function (Promotion $p) use ($backend) {
            $p->banner_preview_url = $backend->resolveMediaUrl($p->banner_url);
            return $p;
        });

        return view('admin.settings', [
            'activeTab' => $tab,
            'pricingRules' => PricingRule::orderBy('service_type')->get(),
            'promotions' => $promotions,
            'aiProviders' => $providers,
            'supportTickets' => $ticketsQuery->limit(50)->get(),
            'currentTicketCategory' => $ticketCategory,
            'waStatus' => $waStatus,
            'aiTestOutput' => session('ai_test_output'),
        ]);
    }

    public function updatePricingRule(Request $request, string $id, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'base_fare' => ['required', 'integer', 'min:0'],
            'base_distance_km' => ['required', 'numeric', 'min:0.1'],
            'per_km_fare' => ['required', 'integer', 'min:0'],
            'min_fare' => ['required', 'integer', 'min:0'],
            'extra_stop_fee' => ['required', 'integer', 'min:0'],
            'platform_fee_fixed' => ['required', 'integer', 'min:0'],
            'driver_commission_pct' => ['required', 'numeric', 'min:0', 'max:100'],
            'store_commission_pct' => ['required', 'numeric', 'min:0', 'max:100'],
        ]);

        $rule = PricingRule::findOrFail($id);
        $before = $rule->only([
            'base_fare', 'base_distance_km', 'per_km_fare', 'min_fare',
            'extra_stop_fee', 'platform_fee_fixed', 'driver_commission_pct', 'store_commission_pct',
        ]);
        $payload = [
            'base_fare' => (int) $data['base_fare'],
            'base_distance_km' => (float) $data['base_distance_km'],
            'per_km_fare' => (int) $data['per_km_fare'],
            'min_fare' => (int) $data['min_fare'],
            'extra_stop_fee' => (int) $data['extra_stop_fee'],
            'platform_fee_fixed' => (int) $data['platform_fee_fixed'],
            'driver_commission_pct' => (float) $data['driver_commission_pct'],
            'store_commission_pct' => (float) $data['store_commission_pct'],
        ];

        $apiRes = $backend->request('PUT', "/v1/admin/pricing-rules/{$rule->id}", $payload);
        if (!$apiRes || !$apiRes->successful()) {
            $rule->update(array_merge($payload, ['updated_at' => now()]));
        } else {
            $rule->update(array_merge($payload, ['updated_at' => now()]));
        }

        OwnerAndGovernanceController::writeAudit(
            'UPDATE_PRICING_RULE',
            'pricing_rules',
            $rule->id,
            $before,
            $payload,
            "Perubahan tarif layanan {$rule->service_type}"
        );

        return redirect()->route('admin.settings', ['tab' => 'tariffs'])
            ->with('status', "Tarif layanan {$rule->service_type} berhasil diperbarui.");
    }

    public function storePromotion(Request $request, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'max:64'],
            'title' => ['required', 'string', 'max:191'],
            'description' => ['nullable', 'string', 'max:500'],
            'discount_type' => ['required', 'in:FIXED,PERCENTAGE'],
            'discount_value' => ['required', 'integer', 'min:1'],
            'min_order_amount' => ['required', 'integer', 'min:0'],
            'quota' => ['required', 'integer', 'min:0'],
            'banner' => ['nullable', 'image', 'mimes:jpg,jpeg,png,webp', 'max:5120'],
        ]);

        $bannerUrl = null;
        if ($request->hasFile('banner')) {
            $uploaded = $backend->uploadFile($request->file('banner'), 'promo');
            if (!$uploaded || empty($uploaded['url'])) {
                return redirect()->route('admin.settings', ['tab' => 'promos'])
                    ->withInput()
                    ->withErrors(['banner' => 'Gagal mengunggah gambar banner promo ke server. Silakan coba lagi.']);
            }
            $bannerUrl = (string) $uploaded['url'];
        }

        $code = strtoupper(trim($data['code']));
        $payload = [
            'code' => $code,
            'title' => trim($data['title']),
            'description' => trim((string) ($data['description'] ?? '')),
            'banner_url' => $bannerUrl,
            'discount_type' => $data['discount_type'],
            'discount_value' => (int) $data['discount_value'],
            'min_order_amount' => (int) $data['min_order_amount'],
            'quota' => (int) $data['quota'],
            'is_active' => true,
        ];

        $apiRes = $backend->request('POST', '/v1/promotions', $payload);
        if (!$apiRes || !$apiRes->successful()) {
            Promotion::updateOrCreate(
                ['code' => $code],
                array_merge($payload, [
                    'id' => Promotion::where('code', $code)->value('id') ?: (string) Str::uuid(),
                    'start_at' => now(),
                    'created_at' => now(),
                ])
            );
        }

        return redirect()->route('admin.settings', ['tab' => 'promos'])
            ->with('status', "Promo {$code} berhasil disimpan.");
    }

    public function updatePromotionBanner(Request $request, string $id, RideOnBackendService $backend)
    {
        $promo = Promotion::findOrFail($id);

        if ($request->boolean('remove_banner')) {
            $backend->request('PUT', "/v1/promotions/{$id}", ['banner_url' => '']);
            $promo->update(['banner_url' => null]);

            return redirect()->route('admin.settings', ['tab' => 'promos'])
                ->with('status', "Banner promo {$promo->code} dihapus.");
        }

        $request->validate([
            'banner' => ['required', 'image', 'mimes:jpg,jpeg,png,webp', 'max:5120'],
        ]);

        $uploaded = $backend->uploadFile($request->file('banner'), 'promo');
        if (!$uploaded || empty($uploaded['url'])) {
            return redirect()->route('admin.settings', ['tab' => 'promos'])
                ->withErrors(['banner' => 'Gagal mengunggah gambar banner promo. Silakan coba lagi.']);
        }

        $bannerUrl = (string) $uploaded['url'];
        $backend->request('PUT', "/v1/promotions/{$id}", ['banner_url' => $bannerUrl]);
        $promo->update(['banner_url' => $bannerUrl]);

        return redirect()->route('admin.settings', ['tab' => 'promos'])
            ->with('status', "Banner promo {$promo->code} berhasil diperbarui.");
    }

    public function togglePromotion(string $id, RideOnBackendService $backend)
    {
        $promo = Promotion::findOrFail($id);
        $next = !$promo->is_active;

        $backend->request('PUT', "/v1/promotions/{$id}", [
            'code' => $promo->code,
            'title' => $promo->title,
            'description' => $promo->description,
            'discount_type' => $promo->discount_type,
            'discount_value' => (int) $promo->discount_value,
            'min_order_amount' => (int) $promo->min_order_amount,
            'quota' => (int) $promo->quota,
            'is_active' => $next,
        ]);

        $promo->update(['is_active' => $next]);

        return redirect()->route('admin.settings', ['tab' => 'promos'])
            ->with('status', "Status promo {$promo->code} diperbarui.");
    }

    public function deletePromotion(string $id, RideOnBackendService $backend)
    {
        $promo = Promotion::findOrFail($id);
        $backend->request('DELETE', "/v1/promotions/{$id}");
        $promo->delete();

        return redirect()->route('admin.settings', ['tab' => 'promos'])
            ->with('status', "Promo {$promo->code} dihapus.");
    }

    public function storeAiProvider(Request $request, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'display_name' => ['required', 'string', 'max:191'],
            'adapter_type' => ['required', 'in:openai_compatible,gemini_native'],
            'base_url' => ['required', 'string', 'max:512'],
            'model_name' => ['required', 'string', 'max:191'],
            'api_key' => ['required', 'string', 'min:6'],
            'priority_order' => ['required', 'integer', 'min:1'],
        ]);

        $apiRes = $backend->request('POST', '/ai/providers', [
            'display_name' => trim($data['display_name']),
            'adapter_type' => $data['adapter_type'],
            'protocol_type' => $data['adapter_type'],
            'base_url' => trim($data['base_url']),
            'model_name' => trim($data['model_name']),
            'api_key' => trim($data['api_key']),
            'priority_order' => (int) $data['priority_order'],
            'priority' => (int) $data['priority_order'],
            'is_active' => true,
        ]);

        if (!$apiRes || !$apiRes->successful()) {
            AiProvider::create([
                'id' => (string) Str::uuid(),
                'display_name' => trim($data['display_name']),
                'adapter_type' => $data['adapter_type'],
                'base_url' => trim($data['base_url']),
                'api_key_encrypted' => $backend->encryptApiKey($data['api_key']),
                'model_name' => trim($data['model_name']),
                'temperature' => 0.70,
                'max_tokens' => 1024,
                'priority_order' => (int) $data['priority_order'],
                'is_active' => true,
                'updated_at' => now(),
            ]);
        }

        return redirect()->route('admin.settings', ['tab' => 'ai'])
            ->with('status', 'Provider AI baru berhasil disimpan (terenkripsi AES-256-GCM).');
    }

    public function toggleAiProvider(string $id, RideOnBackendService $backend)
    {
        $provider = AiProvider::findOrFail($id);
        $next = !$provider->is_active;

        $backend->request('PUT', "/ai/providers/{$id}", ['is_active' => $next]);
        $provider->update(['is_active' => $next, 'updated_at' => now()]);

        return redirect()->route('admin.settings', ['tab' => 'ai'])
            ->with('status', "Status provider {$provider->display_name} diperbarui.");
    }

    public function deleteAiProvider(string $id, RideOnBackendService $backend)
    {
        $provider = AiProvider::findOrFail($id);
        $backend->request('DELETE', "/ai/providers/{$id}");
        $provider->delete();

        return redirect()->route('admin.settings', ['tab' => 'ai'])
            ->with('status', "Provider {$provider->display_name} dihapus.");
    }

    public function testAiPrompt(Request $request, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'prompt' => ['required', 'string', 'max:500'],
        ]);

        $res = $backend->request('POST', '/ai/chat', [
            'session_id' => 'admin_test_' . time(),
            'app_role' => 'ADMIN',
            'message' => trim($data['prompt']),
        ]);

        if ($res && $res->successful()) {
            $output = (string) ($res->json('reply') ?? $res->json('message') ?? 'Respon kosong.');
        } else {
            $activeCount = AiProvider::where('is_active', 1)->count();
            $output = "[Mode Lokal Laravel 9] {$activeCount} provider AI terdaftar di MySQL. Jalankan container ai-service untuk menguji koneksi live LLM ke upstream.";
        }

        return redirect()->route('admin.settings', ['tab' => 'ai'])->with('ai_test_output', $output);
    }

    public function replySupportTicket(Request $request, string $id, RideOnBackendService $backend)
    {
        $data = $request->validate([
            'reply' => ['required', 'string', 'max:2000'],
            'status' => ['required', 'in:IN_PROGRESS,RESOLVED,CLOSED'],
        ]);

        $ticket = SupportTicket::findOrFail($id);
        $replyText = trim($data['reply']);
        $nextStatus = $data['status'];
        $adminId = Auth::id() ?: '00000000-0000-4000-8000-000000000001';

        $apiRes = $backend->request('POST', "/v1/admin/support-tickets/{$id}/reply", [
            'reply' => $replyText,
            'status' => $nextStatus,
        ]);

        if (!$apiRes || !$apiRes->successful()) {
            $ticket->update([
                'admin_reply' => $replyText,
                'status' => $nextStatus,
                'replied_by' => $adminId,
                'replied_at' => now(),
                'updated_at' => now(),
            ]);
        }

        OwnerAndGovernanceController::writeAudit(
            'REPLY_SUPPORT_TICKET',
            'support_tickets',
            $ticket->id,
            ['status' => $ticket->status],
            ['status' => $nextStatus, 'admin_reply' => $replyText],
            'Tindak lanjut keluhan pelanggan'
        );

        return redirect()->route('admin.settings', ['tab' => 'tickets'])
            ->with('status', "Balasan tiket CS berhasil dikirim & status diubah menjadi {$nextStatus}.");
    }

    public function restartWhatsapp(RideOnBackendService $backend)
    {
        $res = $backend->request('POST', '/wa/restart', [], [
            'X-Gateway-Secret' => (string) config('services.rideon.wa_secret'),
        ]);

        $msg = ($res && $res->successful())
            ? 'Permintaan restart sesi WhatsApp Gateway berhasil dikirim.'
            : 'Container wa-gateway belum aktif di jaringan lokal.';

        return redirect()->route('admin.settings', ['tab' => 'whatsapp'])->with('status', $msg);
    }
}
