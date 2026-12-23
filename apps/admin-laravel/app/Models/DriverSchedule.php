<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class DriverSchedule extends Model
{
    protected $table = 'driver_schedules';
    protected $keyType = 'string';
    public $incrementing = false;

    protected $guarded = [];

    protected $casts = [
        'day_of_week' => 'integer',
        'is_active' => 'boolean',
    ];

    public function driver()
    {
        return $this->belongsTo(Driver::class, 'driver_id', 'id');
    }
}
