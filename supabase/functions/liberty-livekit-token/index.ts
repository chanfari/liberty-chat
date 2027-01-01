import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  bytes.forEach((byte) => binary += String.fromCharCode(byte));
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function createLiveKitToken(apiKey: string, apiSecret: string, identity: string, name: string, roomName: string): Promise<string> {
  const encoder = new TextEncoder();
  const header = base64Url(encoder.encode(JSON.stringify({ alg: "HS256", typ: "JWT" })));
  const now = Math.floor(Date.now() / 1000);
  const payload = base64Url(encoder.encode(JSON.stringify({
    iss: apiKey,
    sub: identity,
    iat: now,
    nbf: now - 5,
    exp: now + 60 * 60 * 4,
    name,
    video: {
      roomJoin: true,
      room: roomName,
      canPublish: true,
      canPublishData: true,
      canSubscribe: true,
    },
  })));
  const unsigned = `${header}.${payload}`;
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(apiSecret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(unsigned)));
  return `${unsigned}.${base64Url(signature)}`;
}

Deno.serve(async (request) => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const liveKitUrl = Deno.env.get("LIVEKIT_URL");
    const liveKitApiKey = Deno.env.get("LIVEKIT_API_KEY");
    const liveKitApiSecret = Deno.env.get("LIVEKIT_API_SECRET");
    if (!supabaseUrl || !serviceRoleKey || !liveKitUrl || !liveKitApiKey || !liveKitApiSecret) {
      throw new Error("LiveKit configuration is incomplete");
    }

    const authorization = request.headers.get("Authorization");
    if (!authorization) throw new Error("Authentication required");
    const supabase = createClient(supabaseUrl, serviceRoleKey, {
      global: { headers: { Authorization: authorization } },
    });
    const { data: authData, error: authError } = await supabase.auth.getUser();
    if (authError || !authData.user) throw new Error("Authentication required");

    const { room_id: roomId } = await request.json();
    if (!roomId || typeof roomId !== "string") throw new Error("A valid room ID is required");

    const { data: room, error: roomError } = await supabase
      .from("liberty_rooms")
      .select("id,name,is_public,owner_id")
      .eq("id", roomId)
      .maybeSingle();
    if (roomError) throw roomError;
    if (!room) throw new Error("Room not found");

    const { data: membership } = await supabase
      .from("liberty_room_members")
      .select("role")
      .eq("room_id", roomId)
      .eq("user_id", authData.user.id)
      .maybeSingle();
    if (!room.is_public && !membership) throw new Error("This room is private");

    const { data: bans } = await supabase
      .from("liberty_user_bans")
      .select("user_id")
      .eq("user_id", authData.user.id)
      .limit(1);
    if (bans?.length) throw new Error("This account is suspended");

    const { data: roomBans } = await supabase
      .from("liberty_room_bans")
      .select("room_id")
      .eq("room_id", roomId)
      .limit(1);
    if (roomBans?.length) throw new Error("This room is suspended");

    const { data: profile } = await supabase
      .from("liberty_profiles")
      .select("display_name")
      .eq("id", authData.user.id)
      .maybeSingle();

    const displayName = profile?.display_name || authData.user.user_metadata?.display_name || authData.user.email || "Member";
    const roomName = `liberty-${roomId}`;
    const token = await createLiveKitToken(
      liveKitApiKey,
      liveKitApiSecret,
      authData.user.id,
      displayName,
      roomName,
    );

    return new Response(JSON.stringify({
      token,
      server_url: liveKitUrl,
      room_name: roomName,
    }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (error) {
    return new Response(JSON.stringify({ error: error instanceof Error ? error.message : "LiveKit token error" }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
