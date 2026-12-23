<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Mutasi;
use App\Models\Order;
use App\Models\QrisTransaction;
use App\Services\MutasiService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class AdminMutasiController extends Controller
{
    public function __construct(protected MutasiService $mutasiService)
    {
    }

    /**
     * Pencocokan manual sebuah mutasi UNMATCHED ke transaksi QRIS atau pesanan pending.
     */
    public function manualMatch(Request $request, int $id)
    {
        $mutasi = Mutasi::findOrFail($id);
        $data = $request->validate([
            'reference_id' => ['nullable', 'string', 'max:64'],
            'order_id'     => ['nullable', 'string', 'max:36'],
        ]);

        $actor = 'admin-manual:' . (Auth::id() ?? 'admin');

        if (!empty($data['reference_id'])) {
            $tx = QrisTransaction::where('reference_id', $data['reference_id'])->firstOrFail();
            $res = $this->mutasiService->confirmQrisTransactionPayment($tx, $mutasi, $actor);
            return redirect()
                ->route('admin.finance', ['tab' => 'mutasi'])
                ->with('status', $res['message']);
        }

        if (!empty($data['order_id'])) {
            $order = Order::findOrFail($data['order_id']);
            $this->mutasiService->confirmOrderPayment($order, $mutasi, $actor);
            return redirect()
                ->route('admin.finance', ['tab' => 'mutasi'])
                ->with('status', "Mutasi #{$mutasi->id} berhasil dicocokkan manual ke Pesanan {$order->order_code}.");
        }

        return redirect()
            ->route('admin.finance', ['tab' => 'mutasi'])
            ->with('error', 'Pilih transaksi QRIS atau pesanan yang akan dicocokkan.');
    }
}
