<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class QrisTransaction extends Model
{
    protected $table = 'qris_transactions';
    protected $keyType = 'string';
    public $incrementing = false;

    protected $guarded = [];

    public function user()
    {
        return $this->belongsTo(User::class, 'user_id', 'id');
    }

    public function order()
    {
        return $this->belongsTo(Order::class, 'order_id', 'id');
    }
}
