<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class AiProvider extends Model
{
    protected $table = 'ai_providers';
    protected $keyType = 'string';
    public $incrementing = false;
    const CREATED_AT = null;

    protected $guarded = [];

    protected $casts = [
        'is_active' => 'boolean',
        'temperature' => 'float',
    ];
}
