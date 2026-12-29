<?php

use App\Http\Controllers\Admin\AdminMutasiController;
use App\Http\Controllers\AdminDashboardController;
use App\Http\Controllers\AuthController;
use App\Http\Controllers\OwnerAndGovernanceController;
use Illuminate\Support\Facades\Route;

Route::get('/health', fn () => response()->json([
    'status' => 'ok',
    'service' => 'rideon-admin-laravel9',
    'laravel' => app()->version(),
]));

Route::get('/login', [AuthController::class, 'showLogin'])->name('login');
Route::post('/login', [AuthController::class, 'login'])->name('login.submit');
Route::post('/logout', [AuthController::class, 'logout'])->name('logout');

Route::middleware(['admin'])->group(function () {
    Route::get('/overview', [AdminDashboardController::class, 'overview'])->name('admin.overview');
    Route::get('/', [AdminDashboardController::class, 'overview']);
    Route::post('/overview/ai-summary', [AdminDashboardController::class, 'generateAiSummary'])->name('admin.ai.summary');

    Route::get('/map', [AdminDashboardController::class, 'map'])->name('admin.map');
    Route::get('/map/locations.json', [AdminDashboardController::class, 'mapLocationsJson'])->name('admin.map.json');

    Route::get('/registrations', [AdminDashboardController::class, 'registrations'])->name('admin.registrations');
    Route::post('/registrations/{id}/decide', [AdminDashboardController::class, 'decideRegistration'])->name('admin.registrations.decide');

    Route::get('/orders', [AdminDashboardController::class, 'orders'])->name('admin.orders');
    Route::get('/drivers', [AdminDashboardController::class, 'drivers'])->name('admin.drivers');
    Route::post('/drivers/{id}/toggle', [AdminDashboardController::class, 'toggleDriverStatus'])->name('admin.drivers.toggle');

    Route::get('/stores', [AdminDashboardController::class, 'stores'])->name('admin.stores');
    Route::post('/stores/{id}/toggle', [AdminDashboardController::class, 'toggleStoreStatus'])->name('admin.stores.toggle');

    Route::get('/customers', [AdminDashboardController::class, 'customers'])->name('admin.customers');

    Route::get('/finance', [AdminDashboardController::class, 'finance'])->name('admin.finance');
    Route::post('/finance/qris-setting', [AdminDashboardController::class, 'saveQrisSetting'])->name('admin.finance.qris.setting');
    Route::post('/finance/qris/{referenceId}/confirm', [AdminDashboardController::class, 'confirmQris'])->name('admin.finance.qris.confirm');
    Route::post('/finance/mutasi/{id}/match', [AdminMutasiController::class, 'manualMatch'])->name('admin.finance.mutasi.match');
    Route::post('/finance/withdrawals/{id}/decide', [AdminDashboardController::class, 'decideWithdrawal'])->name('admin.finance.withdrawals.decide');
    Route::post('/finance/talangan/{id}/decide', [AdminDashboardController::class, 'decideTalangan'])->name('admin.finance.talangan.decide');

    Route::get('/settings', [AdminDashboardController::class, 'settings'])->name('admin.settings');
    Route::put('/settings/pricing-rules/{id}', [AdminDashboardController::class, 'updatePricingRule'])->name('admin.settings.pricing.update');

    Route::post('/settings/promotions', [AdminDashboardController::class, 'storePromotion'])->name('admin.settings.promotions.store');
    Route::post('/settings/promotions/{id}/banner', [AdminDashboardController::class, 'updatePromotionBanner'])->name('admin.settings.promotions.banner');
    Route::post('/settings/promotions/{id}/toggle', [AdminDashboardController::class, 'togglePromotion'])->name('admin.settings.promotions.toggle');
    Route::delete('/settings/promotions/{id}', [AdminDashboardController::class, 'deletePromotion'])->name('admin.settings.promotions.delete');

    Route::post('/settings/ai-providers', [AdminDashboardController::class, 'storeAiProvider'])->name('admin.settings.ai.store');
    Route::post('/settings/ai-providers/{id}/toggle', [AdminDashboardController::class, 'toggleAiProvider'])->name('admin.settings.ai.toggle');
    Route::delete('/settings/ai-providers/{id}', [AdminDashboardController::class, 'deleteAiProvider'])->name('admin.settings.ai.delete');
    Route::post('/settings/ai-test', [AdminDashboardController::class, 'testAiPrompt'])->name('admin.settings.ai.test');

    Route::post('/settings/support-tickets/{id}/reply', [AdminDashboardController::class, 'replySupportTicket'])->name('admin.settings.tickets.reply');
    Route::post('/settings/whatsapp/restart', [AdminDashboardController::class, 'restartWhatsapp'])->name('admin.settings.wa.restart');

    // MARBUN Delivery Governance & Operations: Presensi Driver, Laporan Periodik, Audit Log
    Route::get('/attendance', [OwnerAndGovernanceController::class, 'attendance'])->name('admin.attendance');
    Route::post('/attendance', [OwnerAndGovernanceController::class, 'storeAttendance'])->name('admin.attendance.store');
    Route::post('/attendance/schedules', [OwnerAndGovernanceController::class, 'storeSchedule'])->name('admin.attendance.schedules.store');

    Route::get('/reports', [OwnerAndGovernanceController::class, 'reports'])->name('admin.reports');
    Route::get('/reports/export', [OwnerAndGovernanceController::class, 'exportReportsCsv'])->name('admin.reports.export');

    Route::get('/audit-logs', [OwnerAndGovernanceController::class, 'auditLogs'])->name('admin.audit_logs');
});

Route::middleware(['owner'])->prefix('owner')->group(function () {
    Route::get('/dashboard', [OwnerAndGovernanceController::class, 'ownerDashboard'])->name('owner.dashboard');
    Route::post('/wallets/adjust', [OwnerAndGovernanceController::class, 'ownerManualWalletAdjust'])->name('owner.wallets.adjust');
});
