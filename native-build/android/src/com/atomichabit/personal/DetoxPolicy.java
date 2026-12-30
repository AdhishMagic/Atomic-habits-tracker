package com.atomichabit.personal;
// Pure scheduling rules: local device clock, overnight ranges, opt-in and pause.
public final class DetoxPolicy {
 private DetoxPolicy(){}
 public static boolean isActive(long now,long manualEnd,long pauseUntil,boolean scheduled,int start,int end,int minute){
  if(now<pauseUntil)return false;
  if(now<manualEnd)return true;
  if(!scheduled||start<0||start>=1440||end<0||end>=1440||minute<0||minute>=1440||start==end)return false;
  return start<end?(minute>=start&&minute<end):(minute>=start||minute<end);
 }
}
