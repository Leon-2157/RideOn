<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class TalanganClaim extends Model
{
    protected $table = 'talangan_claims';
    protected $keyType = 'string';
    public $incrementing = false;

    protected $guarded = [];

    public function order()
    {
        return $this->belongsTo(Order::class, 'order_id', 'id');
    }

    public function driver()
    {
        return $this->belongsTo(Driver::class, 'driver_id', 'id');
    }
}
