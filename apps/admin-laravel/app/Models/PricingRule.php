<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class PricingRule extends Model
{
    protected $table = 'pricing_rules';
    protected $keyType = 'string';
    public $incrementing = false;
    const CREATED_AT = null;

    protected $guarded = [];

    protected $casts = [
        'is_active' => 'boolean',
        'base_distance_km' => 'float',
        'driver_commission_pct' => 'float',
        'store_commission_pct' => 'float',
    ];
}
