package local.adm.companion;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.os.SystemClock;
import android.util.SparseArray;
import android.view.MotionEvent;
import android.view.View;
import org.json.JSONArray;

final class GamepadView extends View {
    interface Sender { void send(int sequence, JSONArray axes, int buttons, JSONArray hat); }
    private static final String[] LABELS={"A","B","X","Y","L","R","Back","Start","L3","R3","Guide"};
    private static final float[][] POINTS={{.87f,.72f},{.94f,.59f},{.80f,.59f},{.87f,.46f},
        {.13f,.12f},{.87f,.12f},{.42f,.88f},{.58f,.88f},{.20f,.90f},{.72f,.90f},{.50f,.70f}};
    private static final int LEFT=11, RIGHT=12, PAD=13, LT=14, RT=15;
    private final SparseArray<Touch> held = new SparseArray<>();
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Sender sender;
    private float deadzone=.12f, sensitivity=1f;
    private int sequence;
    private long lastSend;
    private String lastReport="";

    static final class Touch {
        final int control;
        float x,y;
        Touch(int control,float x,float y){this.control=control;this.x=x;this.y=y;}
    }

    GamepadView(Context context,float deadzone,float sensitivity,Sender sender) {
        super(context);
        this.deadzone=deadzone;this.sensitivity=sensitivity;this.sender=sender;
        setContentDescription("Virtual controller, analog sticks, direction pad and buttons");
        setBackgroundColor(Color.BLACK);
    }

    private float radius(){return Math.min(getWidth()*.06f,getHeight()*.12f);}
    private float stick(){return Math.min(getWidth()*.105f,getHeight()*.22f);}

    private void circle(Canvas canvas,float x,float y,float radius,String title,boolean active){
        paint.setColor(active?0xff2b9d73:0xff26303a);
        canvas.drawCircle(x*getWidth(),y*getHeight(),radius,paint);
        paint.setColor(Color.WHITE);
        paint.setTextSize(Math.max(12,radius*.42f));
        paint.setTextAlign(Paint.Align.CENTER);
        canvas.drawText(title,x*getWidth(),y*getHeight()-(paint.ascent()+paint.descent())/2,paint);
    }

    private boolean active(int id){
        for(int i=0;i<held.size();i++) if(held.valueAt(i).control==id) return true;
        return false;
    }

    @Override protected void onDraw(Canvas canvas){
        super.onDraw(canvas);
        for(int i=0;i<LABELS.length;i++)circle(canvas,POINTS[i][0],POINTS[i][1],radius(),LABELS[i],active(i));
        circle(canvas,.22f,.57f,stick(),"L stick",active(LEFT));
        circle(canvas,.62f,.53f,stick(),"R stick",active(RIGHT));
        circle(canvas,.41f,.47f,stick()*.78f,"D-pad",active(PAD));
        circle(canvas,.27f,.12f,radius(),"LT",active(LT));
        circle(canvas,.73f,.12f,radius(),"RT",active(RT));
    }

    private boolean within(float x,float y,float nx,float ny,float r){
        return Math.hypot(x-nx*getWidth(),y-ny*getHeight())<=r;
    }

    private int control(float x,float y){
        for(int i=0;i<POINTS.length;i++) if(within(x,y,POINTS[i][0],POINTS[i][1],radius())) return i;
        if(within(x,y,.22f,.57f,stick())) return LEFT;
        if(within(x,y,.62f,.53f,stick())) return RIGHT;
        if(within(x,y,.41f,.47f,stick())) return PAD;
        if(within(x,y,.27f,.12f,radius())) return LT;
        if(within(x,y,.73f,.12f,radius())) return RT;
        return -1;
    }

    private int axis(float value){
        float scaled=Math.max(-1f,Math.min(1f,value*sensitivity));
        return Math.abs(scaled)<deadzone?0:Math.round(32767*scaled);
    }

    private void send(boolean force){
        long now=SystemClock.uptimeMillis();
        if(!force && now-lastSend<32) return;
        int[] axes=new int[6];
        int buttons=0, hx=0, hy=0;
        for(int i=0;i<held.size();i++){
            Touch p=held.valueAt(i);
            int n=p.control;
            if(n<LEFT) buttons|=1<<n;
            else if(n==LEFT || n==RIGHT){
                int base=n==LEFT?0:2;
                axes[base]=axis((p.x-(n==LEFT?.22f:.62f)*getWidth())/Math.max(1,stick()));
                axes[base+1]=axis((p.y-(n==LEFT?.57f:.53f)*getHeight())/Math.max(1,stick()));
            }else if(n==PAD){
                float x=(p.x-.41f*getWidth())/Math.max(1,stick());
                float y=(p.y-.47f*getHeight())/Math.max(1,stick());
                hx=Math.abs(x)>.23f?(x>0?1:-1):0;
                hy=Math.abs(y)>.23f?(y>0?1:-1):0;
            }else axes[n==LT?4:5]=32767;
        }
        JSONArray values=new JSONArray();
        for(int value:axes)values.put(value);
        JSONArray hat=new JSONArray().put(hx).put(hy);
        String current=values.toString()+":"+buttons+":"+hat;
        if(current.equals(lastReport))return;
        lastReport=current;
        lastSend=now;
        sender.send(++sequence,values,buttons,hat);
    }

    @Override public boolean onTouchEvent(MotionEvent event){
        int action=event.getActionMasked(),index=event.getActionIndex();
        if(action==MotionEvent.ACTION_DOWN || action==MotionEvent.ACTION_POINTER_DOWN){
            float x=event.getX(index),y=event.getY(index);
            int id=control(x,y);
            if(id>=0 && !active(id))held.put(event.getPointerId(index),new Touch(id,x,y));
        }else if(action==MotionEvent.ACTION_MOVE){
            for(int p=0;p<event.getPointerCount();p++){
                Touch touch=held.get(event.getPointerId(p));
                if(touch!=null){touch.x=event.getX(p);touch.y=event.getY(p);}
            }
        }else if(action==MotionEvent.ACTION_UP || action==MotionEvent.ACTION_POINTER_UP)
            held.remove(event.getPointerId(index));
        else if(action==MotionEvent.ACTION_CANCEL) held.clear();
        send(action!=MotionEvent.ACTION_MOVE);
        invalidate();
        return true;
    }
}
