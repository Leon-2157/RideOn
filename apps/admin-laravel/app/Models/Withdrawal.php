<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class Withdrawal extends Model
{
    protected $table = 'withdrawals';
    protected $keyType = 'string';
    public $incrementing = false;
    const UPDATED_AT = null;

    protected $guarded = [];

    public function requester()
    {
        return $this->belongsTo(User::class, 'requester_user_id', 'id');
    }

    public function wallet()
    {
        return $this->belongsTo(Wallet::class, 'wallet_id', 'id');
    }
}
